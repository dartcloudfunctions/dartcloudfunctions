// import 'package:dartcloudfunctions_api/config/app_config.dart';
// import 'package:postgres/postgres.dart';
// import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

// class Database {
//   static late final Connection _userProfilesConnection;
//   static late final Connection _applicationDataConnection;

//   static Connection get userProfiles => _userProfilesConnection;
//   static Connection get applicationData => _applicationDataConnection;

//   static Future<void> connect() async {
//     final logger = LOGGING.Logger('DartCloudFunctions');
//     late AppConfig config;

//     try {
//       config = await AppConfig.fromEnvironment();
//       print('✅ Environment variables loaded');
//     } catch (e, stackTrace) {
//       logger.severe('❌ Failed to load environment variables', e, stackTrace);
//       rethrow;
//     }

//     final host = config.dbHost.trim();
//     final port = config.dbProxyPort;
//     final user = config.dbUsername;
//     final userProfilesDb = config.userProfilesDatabaseName;
//     final appDataDb = config.applicationDatabaseName;

//     logger.info('📦 DB Config Loaded:');
//     logger.info('🔹 DB Host: $host');
//     logger.info('🔹 DB Proxy Port: $port');
//     logger.info('🔹 DB Username: $user');
//     logger.info('🔹 Application Database Name: $appDataDb');
//     logger.info('🔹 User Profiles Database Name: $userProfilesDb');

//     if (user.isEmpty || userProfilesDb.isEmpty || appDataDb.isEmpty) {
//       final msg = '❌ Missing required environment variables in .env';
//       logger.severe(msg);
//       throw Exception(msg);
//     }

//     try {
//       _userProfilesConnection = await Connection.open(
//         Endpoint(
//           host: host,
//           port: port,
//           database: userProfilesDb,
//           username: user,
//         ),
//         settings: const ConnectionSettings(sslMode: SslMode.disable),
//       );
//       logger.info('✅ Connected to user_profiles database');
//     } catch (e, stackTrace) {
//       logger.severe(
//         '❌ Failed to connect to user_profiles database',
//         e,
//         stackTrace,
//       );
//       rethrow;
//     }

//     try {
//       _applicationDataConnection = await Connection.open(
//         Endpoint(host: host, port: port, database: appDataDb, username: user),
//         settings: const ConnectionSettings(sslMode: SslMode.disable),
//       );
//       logger.info('✅ Connected to application_data database');
//     } catch (e, stackTrace) {
//       logger.severe(
//         '❌ Failed to connect to application_data database',
//         e,
//         stackTrace,
//       );
//       rethrow;
//     }
//   }

//   static Future<void> close() async {
//     await _userProfilesConnection.close();
//     await _applicationDataConnection.close();
//     print('✅ Database connections closed');
//   }
// }
