import 'package:dartcloudfunctions_api/modules/feature_flag/feature_flag_service.dart';
import 'package:test/test.dart';

void main() {
  group('FeatureFlagService.normalizeNumericLimit', () {
    test('forces standard plan project and function limits to unlimited', () {
      expect(
        FeatureFlagService.normalizeNumericLimit(
          'limits.global.max_projects',
          1,
          planType: 'standard',
        ),
        -1,
      );
      expect(
        FeatureFlagService.normalizeNumericLimit(
          'limits.project.max_functions',
          20,
          planType: 'standard',
        ),
        -1,
      );
    });

    test('forces enhanced plan project and function limits to unlimited', () {
      expect(
        FeatureFlagService.normalizeNumericLimit(
          'limits.global.max_projects',
          5,
          planType: 'enhanced',
        ),
        -1,
      );
      expect(
        FeatureFlagService.normalizeNumericLimit(
          'limits.project.max_functions',
          50,
          planType: 'enhanced',
        ),
        -1,
      );
    });

    test('forces enterprise plan project and function limits to unlimited', () {
      expect(
        FeatureFlagService.normalizeNumericLimit(
          'limits.global.max_projects',
          5,
          planType: 'enterprise',
        ),
        -1,
      );
      expect(
        FeatureFlagService.normalizeNumericLimit(
          'limits.project.max_functions',
          50,
          planType: 'enterprise',
        ),
        -1,
      );
    });

    test('leaves other plans and flags unchanged', () {
      expect(
        FeatureFlagService.normalizeNumericLimit(
          'limits.global.max_projects',
          100,
          planType: 'sandbox',
        ),
        100,
      );
      expect(
        FeatureFlagService.normalizeNumericLimit(
          'features.compute.max_runtime_seconds',
          30,
          planType: 'standard',
        ),
        30,
      );
    });
  });
}
