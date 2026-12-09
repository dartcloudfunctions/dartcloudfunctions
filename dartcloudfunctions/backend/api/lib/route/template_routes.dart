// import 'package:dartcloudfunctions_api/modules/function/alert_type/alert_type_controller.dart';
// import 'package:dartcloudfunctions_api/modules/function/dart_runtime_controller.dart';
// import 'package:dartcloudfunctions_api/modules/function/event_template_controller.dart';
// import 'package:dartcloudfunctions_api/modules/function/function_template_controller.dart';
// import 'package:dartcloudfunctions_api/modules/function/integration_template_controller.dart';
// import 'package:dartcloudfunctions_api/modules/function/trigger_type_controller.dart';
// import 'package:ds_shelf/ds_shelf.dart';
// import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';

// class TemplateRoutes {
//   static Future<TemplateRoutes> create() async {
//     return TemplateRoutes();
//   }

//   Router get router {
//     final router = Router();

//     final protected = Pipeline()
//         .addMiddleware(authenticateFirebaseToken())
//         .addHandler(
//           Router()
//             ..mount('/integration-templates', getIntegrationTemplates)
//             ..mount('/function-templates', getFunctionTemplates)
//             ..mount('/event-templates', getEventTemplates)
//             ..mount('/trigger-types', getTriggerTypes)
//             ..mount('/alert-types', getAlertTypes),
//         );

//     router.mount('/', protected);

//     return router;
//   }
// }
