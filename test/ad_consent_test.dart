import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/services/reward_ad_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('UMP helpers degrade gracefully without a platform channel', () async {
    // Widget/unit tests have no Android UMP runtime: every plugin call
    // fails underneath. The helpers must swallow that (false / no-throw)
    // so Settings simply keeps its consent row hidden and the shop keeps
    // its ad button inert instead of crashing on a missing channel.
    expect(await RewardAdService.isPrivacyOptionsRequired(), isFalse);
    expect(RewardAdService.showPrivacyOptionsForm, returnsNormally);
  });
}
