import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:dartcloudfunctions_api/modules/project/project_controller.dart';
import 'package:dartcloudfunctions_api/modules/project/project_service.dart';
import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';
import 'package:dartcloudfunctions_infra/persistence/project_repository_impl.dart';
import 'package:dartcloudfunctions_api/config/app_config.dart'; // 👈 Added Import

class ProjectRoutes {
  final ProjectController projectController;
  final PostgresPool pool; // 👈 Store pool
  final AppConfiguration config; // 👈 Store config

  // 1. Update Constructor
  ProjectRoutes(this.projectController, this.pool, this.config);

  // 2. Update Factory to accept Config
  static Future<ProjectRoutes> create(
    PostgresPool dbPool,
    AppConfiguration config, // 👈 Accept config
  ) async {
    final projectRepository = ProjectRepositoryImpl(dbPool);
    final projectService = ProjectService(projectRepository);
    final projectController = ProjectController(projectService);

    // Pass dependencies to constructor
    return ProjectRoutes(projectController, dbPool, config);
  }

  Router get router {
    final router = Router();

    final protected = Pipeline()
        // ✅ 3. Pass dependencies to Middleware
        .addMiddleware(authenticateFirebaseToken(pool, config))
        .addHandler(
          Router()
            ..post('/create-projects', projectController.createProject)
            ..get(
              '/projects-usage/<organizationName>',
              projectController.getProjectUsage,
            )
            ..delete('/delete-project', projectController.deleteProject)
            ..get('/projects-list/<organizationName>', (
              Request req,
              String organizationName,
            ) {
              return projectController.listProjects(req, organizationName);
            })
            ..patch('/set-default-project', projectController.setDefaultProject)
            ..get('/default-project/<organizationName>', (
              Request req,
              String organizationName,
            ) {
              return projectController.getDefaultProject(req, organizationName);
            })
            ..get('/projects-count/<organizationName>', (
              Request req,
              String organizationName,
            ) {
              return projectController.getProjectsCount(req, organizationName);
            }),
        );

    router.mount('/', protected);

    return router;
  }
}
