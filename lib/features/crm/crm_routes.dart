import 'package:go_router/go_router.dart';

import 'screens/deal_details_screen.dart';
import 'screens/leads_screen.dart';
import 'screens/pipeline_screen.dart';
import 'screens/tasks_screen.dart';

final List<RouteBase> crmRoutes = [
  GoRoute(
    path: '/crm/pipeline',
    name: 'crm-pipeline',
    builder: (context, state) => const PipelineScreen(),
  ),
  GoRoute(
    path: '/crm/deals/:id',
    name: 'crm-deal',
    builder: (context, state) =>
        DealDetailsScreen(dealId: state.pathParameters['id']!),
  ),
  GoRoute(
    path: '/crm/tasks',
    name: 'crm-tasks',
    builder: (context, state) => const TasksScreen(),
  ),
  GoRoute(
    path: '/crm/leads',
    name: 'crm-leads',
    builder: (context, state) => const LeadsScreen(),
  ),
];
