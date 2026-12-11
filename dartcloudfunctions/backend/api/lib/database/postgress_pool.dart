import 'dart:async';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:postgres/postgres.dart';
import 'package:synchronized/synchronized.dart';

class PostgresPool {
  final LOGGING.Logger _logger = LOGGING.Logger('DartCloudFunctions');
  final AppConfiguration _config;

  final int _maxConnections;
  final Duration _connectTimeout;
  final Duration _queryTimeout;
  final Duration _idleTimeout;
  final Duration _maxLifetime;
  final String _applicationName;

  static PostgresPool? _sharedPool;

  static int _appConnectionCounter = 0;
  static int _userConnectionCounter = 0;

  static final Map<String, _ConnectionSlot> _appConnectionPool = {};
  static final Map<String, _ConnectionSlot> _userConnectionPool = {};

  static int _consecutiveErrors = 0;
  static final int _errorThreshold = 3;
  static DateTime? _lastErrorTime;
  static final _poolLock = Lock();
  static bool _schemaInitialized = false;
  static Timer? _cleanupTimer;
  static Duration _activeIdleTimeout = const Duration(seconds: 60);
  static Duration _activeMaxLifetime = const Duration(minutes: 30);

  static PostgresPool shared(AppConfiguration config) {
    final existing = _sharedPool;
    if (existing != null) {
      existing._activateSettings();
      return existing;
    }

    final pool = PostgresPool(config: config);
    _sharedPool = pool;
    return pool;
  }

  PostgresPool({
    required AppConfiguration config,
    int? maxConnections,
    Duration connectTimeout = const Duration(seconds: 30),
    Duration queryTimeout = const Duration(seconds: 30),
    Duration? idleTimeout,
    Duration? maxLifetime,
    String applicationName = 'dartcloudfunctions-api',
  }) : _config = config,
       _maxConnections = maxConnections ?? config.dbPoolMaxConnections,
       _connectTimeout = connectTimeout,
       _queryTimeout = queryTimeout,
       _idleTimeout = idleTimeout ?? config.dbPoolIdleTimeout,
       _maxLifetime = maxLifetime ?? config.dbPoolMaxLifetime,
       _applicationName = applicationName {
    if (_maxConnections < 1) {
      throw ArgumentError.value(
        _maxConnections,
        'maxConnections',
        'must be greater than zero',
      );
    }
    if (_idleTimeout <= Duration.zero) {
      throw ArgumentError.value(
        _idleTimeout,
        'idleTimeout',
        'must be greater than zero',
      );
    }
    if (_maxLifetime <= Duration.zero) {
      throw ArgumentError.value(
        _maxLifetime,
        'maxLifetime',
        'must be greater than zero',
      );
    }

    _activateSettings();
  }

  Future<void> initialize() async {
    _activateSettings();
    _ensureCleanupTimer();
    _logger.info(
      'Initializing Cloud SQL connection pools '
      '(maxConnectionsPerDatabase=$_maxConnections, '
      'idleTimeout=${_idleTimeout.inSeconds}s, '
      'maxLifetime=${_maxLifetime.inSeconds}s)...',
    );

    Connection? testAppConn;
    Connection? testUserConn;

    try {
      testAppConn = await _createConnection('application_data');
      testUserConn = await _createConnection('user_profiles');

      await testAppConn.execute('SELECT 1');
      await testUserConn.execute('SELECT 1');

      if (!_schemaInitialized) {
        await _validateRequiredTables(
          connection: testAppConn,
          database: 'application_data',
          requiredTables: const [
            'projects',
            'functions',
            'project_integrations',
            'enterprise_leads',
          ],
        );
        await _validateRequiredTables(
          connection: testUserConn,
          database: 'user_profiles',
          requiredTables: const ['user_product_tours'],
        );
        _schemaInitialized = true;
      }
    } catch (e, stack) {
      _logger.severe('Failed to initialize connection pools: $e', e, stack);
      throw DatabaseConnectionException('Initialization failed', cause: e);
    } finally {
      if (testAppConn != null) {
        await testAppConn.close();
      }
      if (testUserConn != null) {
        await testUserConn.close();
      }
    }
  }

  Future<void> _validateRequiredTables({
    required Connection connection,
    required String database,
    required List<String> requiredTables,
  }) async {
    final missing = <String>[];

    for (final table in requiredTables) {
      final rs = await connection.execute(
        Sql.named('SELECT to_regclass(@qualifiedTable) AS relation_name'),
        parameters: {'qualifiedTable': 'public.$table'},
      );
      final relationName = rs.first.toColumnMap()['relation_name'];
      if (relationName == null) {
        missing.add(table);
      }
    }

    if (missing.isNotEmpty) {
      throw DatabaseConnectionException(
        'Missing required tables in $database: ${missing.join(', ')}. '
        'Run the required SQL from backend/internal-tooling/sql for this environment.',
        code: 'SCHEMA_MISSING_TABLES',
      );
    }
  }

  Future<Connection> getAppConnection() async {
    return _getConnection(
      'application_data',
      _appConnectionPool,
      _appConnectionCounter++,
      'app',
    );
  }

  Future<Connection> getUserConnection() async {
    return _getConnection(
      'user_profiles',
      _userConnectionPool,
      _userConnectionCounter++,
      'user',
    );
  }

  /// One bounded connection owned by a suite setup transaction. It must not
  /// share a pooled session with unrelated product requests.
  Future<Connection> openSuiteConnection() => Connection.open(
    Endpoint(
      host: _config.dbProxyHost.trim(),
      port: _config.dbProxyPort,
      database: 'application_data',
      username: _config.dbUsername,
    ),
    settings: const ConnectionSettings(
      sslMode: SslMode.disable,
      connectTimeout: Duration(seconds: 5),
      queryTimeout: Duration(seconds: 5),
      applicationName: 'dartcloudfunctions-suite',
    ),
  );

  Future<List<Map<String, dynamic>>> queryApp(
    String query, {
    Map<String, dynamic>? substitutionValues,
    int maxRetries = 3,
  }) async {
    return _executeQuery(
      query,
      getAppConnection,
      substitutionValues: substitutionValues,
      maxRetries: maxRetries,
    );
  }

  Future<List<Map<String, dynamic>>> queryUser(
    String query, {
    Map<String, dynamic>? substitutionValues,
    int maxRetries = 3,
  }) async {
    return _executeQuery(
      query,
      getUserConnection,
      substitutionValues: substitutionValues,
      maxRetries: maxRetries,
    );
  }

  Future<Connection> _createConnection(String database) async {
    _logger.fine('Connecting to $database via ${_connectionTypeLabel()}');

    return Connection.open(
      Endpoint(
        host: _config.dbProxyHost.trim(),
        port: _config.dbProxyPort,
        database: database,
        username: _config.dbUsername,
      ),
      settings: ConnectionSettings(
        sslMode: SslMode.disable,
        connectTimeout: _connectTimeout,
        queryTimeout: _queryTimeout,
        applicationName: _applicationName,
      ),
    );
  }

  Future<Connection> _getConnection(
    String database,
    Map<String, _ConnectionSlot> pool,
    int counter,
    String poolType,
  ) async {
    return _poolLock.synchronized(() async {
      _activateSettings();
      await _closeExpiredConnections(pool, poolType);

      if (_consecutiveErrors >= _errorThreshold && _lastErrorTime != null) {
        final timeSince = DateTime.now().difference(_lastErrorTime!);
        if (timeSince.inSeconds < 30) {
          await Future.delayed(const Duration(seconds: 5));
        }
      }

      final connectionId = _selectConnectionId(pool, counter, poolType);
      final existing = pool[connectionId];

      if (existing != null) {
        if (existing.activeOperations > 0) {
          return _ManagedConnection(
            existing,
            reconnect: () => _getConnection(database, pool, counter, poolType),
          );
        }

        try {
          await existing
              .use(() => existing.connection.execute('SELECT 1'))
              .timeout(const Duration(seconds: 3));
          _consecutiveErrors = 0;
          return _ManagedConnection(
            existing,
            reconnect: () => _getConnection(database, pool, counter, poolType),
          );
        } catch (e) {
          _logger.warning('$poolType connection unhealthy: $e');
          await _closeConnection(connectionId, pool);
          _recordError();
        }
      }

      int attempts = 0;
      while (attempts < 3) {
        attempts++;
        try {
          final conn = await _createConnection(database);
          await conn.execute('SELECT 1');
          final slot = _ConnectionSlot(conn);
          pool[connectionId] = slot;
          _consecutiveErrors = 0;
          return _ManagedConnection(
            slot,
            reconnect: () => _getConnection(database, pool, counter, poolType),
          );
        } catch (e) {
          _recordError();
          _logger.warning('$poolType connection attempt $attempts failed: $e');
          await Future.delayed(Duration(milliseconds: 500 * attempts));
        }
      }

      throw DatabaseConnectionException(
        'Failed to establish $poolType connection after 3 retries',
        code: 'CONNECTION_FAILED',
      );
    });
  }

  String _selectConnectionId(
    Map<String, _ConnectionSlot> pool,
    int counter,
    String poolType,
  ) {
    String? missingConnectionId;

    for (var offset = 0; offset < _maxConnections; offset++) {
      final connectionId =
          '${poolType}_conn_${(counter + offset) % _maxConnections}';
      final slot = pool[connectionId];

      if (slot == null) {
        missingConnectionId ??= connectionId;
        continue;
      }

      if (slot.activeOperations == 0 && !slot.isExpired(_maxLifetime)) {
        return connectionId;
      }
    }

    return missingConnectionId ??
        '${poolType}_conn_${counter % _maxConnections}';
  }

  Future<void> _closeExpiredConnections(
    Map<String, _ConnectionSlot> pool,
    String poolType,
  ) async {
    final entries = pool.entries.toList();

    for (final entry in entries) {
      final slot = entry.value;
      if (slot.activeOperations > 0) {
        continue;
      }

      final isOverflow = _isOverflowConnectionId(entry.key, poolType);
      if (!slot.connection.isOpen ||
          slot.isIdle(_idleTimeout) ||
          slot.isExpired(_maxLifetime) ||
          isOverflow) {
        await _closeConnection(entry.key, pool);
      }
    }
  }

  bool _isOverflowConnectionId(String connectionId, String poolType) {
    final prefix = '${poolType}_conn_';
    if (!connectionId.startsWith(prefix)) {
      return false;
    }

    final index = int.tryParse(connectionId.substring(prefix.length));
    return index != null && index >= _maxConnections;
  }

  String _connectionTypeLabel() => 'Cloud SQL proxy with service account auth';

  Future<List<Map<String, dynamic>>> _executeQuery(
    String query,
    Future<Connection> Function() getConnection, {
    Map<String, dynamic>? substitutionValues,
    int maxRetries = 3,
  }) async {
    Connection? conn;
    int attempts = 0;
    dynamic lastError;

    while (attempts < maxRetries) {
      attempts++;
      try {
        conn = await getConnection();
        final result = await conn
            .execute(Sql.named(query), parameters: substitutionValues ?? {})
            .timeout(_queryTimeout);

        return result.map((row) => row.toColumnMap()).toList();
      } catch (e) {
        lastError = e;
        _logger.warning('Query attempt $attempts failed: $e');
        await Future.delayed(Duration(milliseconds: 300 * attempts * attempts));
      }
    }

    throw DatabaseConnectionException(
      'Query execution failed: $lastError',
      code: 'QUERY_FAILED',
      cause: lastError,
    );
  }

  Future<void> _closeConnection(
    String id,
    Map<String, _ConnectionSlot> pool,
  ) async {
    final slot = pool.remove(id);
    if (slot == null) {
      return;
    }

    if (slot.activeOperations > 0) {
      pool[id] = slot;
      return;
    }

    try {
      await slot.close();
    } catch (e) {
      _logger.warning('Error closing $id: $e');
    }
  }

  void _recordError() {
    _lastErrorTime = DateTime.now();
    _consecutiveErrors++;
  }

  Future<void> close() async {
    _logger.info('Closing all DB connections...');
    _cleanupTimer?.cancel();
    _cleanupTimer = null;

    for (final id in _appConnectionPool.keys.toList()) {
      await _closeConnection(id, _appConnectionPool);
    }
    for (final id in _userConnectionPool.keys.toList()) {
      await _closeConnection(id, _userConnectionPool);
    }

    _schemaInitialized = false;
    _consecutiveErrors = 0;
    if (identical(_sharedPool, this)) {
      _sharedPool = null;
    }
  }

  Map<String, dynamic> getStats() {
    return {
      'appConnections': _appConnectionPool.length,
      'userConnections': _userConnectionPool.length,
      'activeAppOperations': _activeOperations(_appConnectionPool),
      'activeUserOperations': _activeOperations(_userConnectionPool),
      'maxConnectionsPerDatabase': _maxConnections,
      'idleTimeoutSeconds': _idleTimeout.inSeconds,
      'maxLifetimeSeconds': _maxLifetime.inSeconds,
      'lastErrorTime': _lastErrorTime?.toIso8601String(),
      'consecutiveErrors': _consecutiveErrors,
      'schemaInitialized': _schemaInitialized,
      'connectionType': _connectionTypeLabel(),
    };
  }

  int _activeOperations(Map<String, _ConnectionSlot> pool) {
    return pool.values.fold<int>(
      0,
      (total, slot) => total + slot.activeOperations,
    );
  }

  void _activateSettings() {
    _activeIdleTimeout = _idleTimeout;
    _activeMaxLifetime = _maxLifetime;
  }

  static void _ensureCleanupTimer() {
    _cleanupTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_cleanupIdleConnections().catchError((_) {}));
    });
  }

  static Future<void> _cleanupIdleConnections() async {
    await _poolLock.synchronized(() async {
      await _cleanupPool(_appConnectionPool);
      await _cleanupPool(_userConnectionPool);
    });
  }

  static Future<void> _cleanupPool(Map<String, _ConnectionSlot> pool) async {
    for (final entry in pool.entries.toList()) {
      final slot = entry.value;
      if (slot.activeOperations > 0) {
        continue;
      }

      if (!slot.connection.isOpen ||
          slot.isIdle(_activeIdleTimeout) ||
          slot.isExpired(_activeMaxLifetime)) {
        pool.remove(entry.key);
        await slot.close();
      }
    }
  }
}

final class _ConnectionSlot {
  final Connection connection;
  final Lock _operationLock = Lock();
  final DateTime openedAt;
  DateTime lastUsedAt;
  int activeOperations = 0;
  bool _closing = false;

  _ConnectionSlot(this.connection)
    : openedAt = DateTime.now(),
      lastUsedAt = DateTime.now();

  bool get isOpen => !_closing && connection.isOpen;

  Future<T> use<T>(Future<T> Function() operation) async {
    if (!isOpen) {
      throw DatabaseConnectionException(
        'Pooled connection is closed',
        code: 'CONNECTION_CLOSED',
      );
    }

    activeOperations++;
    try {
      return await _operationLock.synchronized(() async {
        if (!isOpen) {
          throw DatabaseConnectionException(
            'Pooled connection is closed',
            code: 'CONNECTION_CLOSED',
          );
        }
        return operation();
      });
    } finally {
      activeOperations--;
      touch();
    }
  }

  void touch() {
    lastUsedAt = DateTime.now();
  }

  bool isIdle(Duration idleTimeout) {
    return DateTime.now().difference(lastUsedAt) >= idleTimeout;
  }

  bool isExpired(Duration maxLifetime) {
    return DateTime.now().difference(openedAt) >= maxLifetime;
  }

  Future<void> close({bool force = false}) async {
    if (_closing && !connection.isOpen) {
      return;
    }

    _closing = true;
    await connection.close(force: force);
  }
}

final class _ManagedConnection implements Connection {
  _ConnectionSlot _slot;
  final Future<Connection> Function()? _reconnect;

  _ManagedConnection(this._slot, {Future<Connection> Function()? reconnect})
    : _reconnect = reconnect;

  @override
  bool get isOpen => _slot.isOpen;

  @override
  TransactionStatus get transactionStatus => _slot.connection.transactionStatus;

  @override
  Future<void> get closed => _slot.connection.closed;

  @override
  ConnectionInfo get info => _slot.connection.info;

  @override
  Channels get channels => _slot.connection.channels;

  @override
  Future<Statement> prepare(Object query) {
    return _withHealthySlot((slot) => slot.connection.prepare(query));
  }

  @override
  Future<Result> execute(
    Object query, {
    Object? parameters,
    bool ignoreRows = false,
    QueryMode? queryMode,
    Duration? timeout,
  }) {
    return _withHealthySlot(
      (slot) => slot.connection.execute(
        query,
        parameters: parameters,
        ignoreRows: ignoreRows,
        queryMode: queryMode,
        timeout: timeout,
      ),
    );
  }

  @override
  Future<R> run<R>(
    Future<R> Function(Session session) fn, {
    SessionSettings? settings,
  }) {
    return _withHealthySlot(
      (slot) => slot.connection.run(fn, settings: settings),
    );
  }

  @override
  Future<R> runTx<R>(
    Future<R> Function(TxSession session) fn, {
    TransactionSettings? settings,
  }) {
    return _withHealthySlot(
      (slot) => slot.connection.runTx(fn, settings: settings),
    );
  }

  @override
  Future<void> close({bool force = false}) async {
    if (force) {
      await _slot.close(force: true);
      return;
    }

    _slot.touch();
  }

  Future<T> _withHealthySlot<T>(
    Future<T> Function(_ConnectionSlot slot) operation,
  ) async {
    try {
      return await _slot.use(() => operation(_slot));
    } catch (e) {
      if (!_isClosedConnectionError(e) || _reconnect == null) {
        rethrow;
      }

      final replacement = await _reconnect();
      if (replacement is! _ManagedConnection) {
        rethrow;
      }

      _slot = replacement._slot;
      return _slot.use(() => operation(_slot));
    }
  }

  bool _isClosedConnectionError(Object error) {
    if (error is DatabaseConnectionException &&
        error.code == 'CONNECTION_CLOSED') {
      return true;
    }

    final message = error.toString().toLowerCase();
    return message.contains('connection is closed') ||
        message.contains('connection closed') ||
        message.contains('connection was closed');
  }
}

class DatabaseConnectionException implements Exception {
  final String message;
  final String? code;
  final Object? cause;

  DatabaseConnectionException(this.message, {this.code, this.cause});

  @override
  String toString() => code != null ? '[$code] $message' : message;
}
