import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/model/optional_range.dart';
import 'package:hiddify/features/log/model/log_level.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/singbox/model/singbox_config_option.dart';

SingboxConfigOption _config({
  BalancerStrategy strategy = BalancerStrategy.roundRobin,
  List<String> priorityOrder = const <String>[],
  int priorityFailures = 2,
  int priorityRecoveries = 2,
  int priorityProbeInterval = 15,
  int priorityStandbyInterval = 120,
  int priorityRecoveryInterval = 30,
  int priorityMinDwell = 60,
  int priorityStability = 120,
  int priorityAllDownInterval = 60,
  int priorityLookahead = 2,
}) => SingboxConfigOption(
  region: 'other',
  balancerStrategy: strategy,
  priorityOrder: priorityOrder,
  priorityFailures: priorityFailures,
  priorityRecoveries: priorityRecoveries,
  priorityProbeInterval: priorityProbeInterval,
  priorityStandbyInterval: priorityStandbyInterval,
  priorityRecoveryInterval: priorityRecoveryInterval,
  priorityMinDwell: priorityMinDwell,
  priorityStability: priorityStability,
  priorityAllDownInterval: priorityAllDownInterval,
  priorityLookahead: priorityLookahead,
  executeConfigAsIs: false,
  logLevel: LogLevel.warn,
  resolveDestination: false,
  ipv6Mode: IPv6Mode.ipv4Only,
  remoteDnsAddress: 'tcp://8.8.8.8',
  remoteDnsDomainStrategy: DomainStrategy.auto,
  directDnsAddress: 'udp://1.1.1.1',
  directDnsDomainStrategy: DomainStrategy.auto,
  mixedPort: 12334,
  tproxyPort: 12335,
  directPort: 12337,
  redirectPort: 12336,
  enableMixedPort: true,
  enableTproxyPort: false,
  enableDirectPort: false,
  enableRedirectPort: false,
  tunImplementation: TunImplementation.sing15,
  mtu: 9000,
  strictRoute: true,
  connectionTestUrl: 'http://captive.apple.com/hotspot-detect.html',
  urlTestInterval: const Duration(minutes: 10),
  enableClashApi: true,
  clashApiPort: 16756,
  enableTun: false,
  setSystemProxy: false,
  allowConnectionFromLan: false,
  lanSharingPassword: '',
  lanSharingPort: 12338,
  localProxyAuth: false,
  localProxyInVpn: false,
  enableFakeDns: false,
  independentDnsCache: true,
  routeRule: const <String, dynamic>{},
  tlsTricks: const SingboxTlsTricks(
    enableFragment: false,
    fragmentSize: OptionalRange(),
    fragmentSleep: OptionalRange(),
    mixedSniCase: false,
    enablePadding: false,
    paddingSize: OptionalRange(),
  ),
  chainStatus: ChainStatus.off,
  extraSecurity: const SingboxExtraSecurityOption(
    mode: 'warp_auto',
    warp: SingboxExtraSecurityWarpOption(licenseKey: ''),
    psiphon: SingboxExtraSecurityPsiphonOption(region: PsiphonRegion.auto, conduitPairingId: ''),
    profile: SingboxExtraSecurityProfileOption(id: null),
  ),
  unblocker: const SingboxUnblockerOption(
    mode: 'warp_auto',
    warp: SingboxUnblockerWarpOption(
      licenseKey: '',
      cleanIp: '',
      cleanPort: 0,
      noise: OptionalRange(),
      noiseSize: OptionalRange(),
      noiseDelay: OptionalRange(),
      noiseMode: '',
    ),
    psiphon: SingboxUnblockerPsiphonOption(region: PsiphonRegion.auto, conduitPairingId: ''),
    profile: SingboxUnblockerProfileOption(id: null),
  ),
);

void main() {
  group('the priority strategy', () {
    test('is one value of the existing balance strategy and serializes by its key', () {
      expect(BalancerStrategy.priority.key, 'priority');
      expect(
        BalancerStrategy.values.map((value) => value.key),
        containsAll(['round-robin', 'consistent-hashing', 'sticky-sessions', 'priority']),
      );

      final config = _config(strategy: BalancerStrategy.priority);
      final json = config.toJson();
      expect(json['balancer-strategy'], 'priority');
      expect(json['default-proxy'], 'balance');
      expect(SingboxConfigOption.fromJson(json).balancerStrategy, BalancerStrategy.priority);
    });

    test('shows its options only when selected', () {
      expect(BalancerStrategy.priority.showsPriorityOptions, isTrue);
      for (final strategy in [
        BalancerStrategy.roundRobin,
        BalancerStrategy.consistentHash,
        BalancerStrategy.stickySession,
      ]) {
        expect(strategy.showsPriorityOptions, isFalse);
      }
    });
  });

  group('priority options', () {
    test('keep the Stage 4.1 defaults, with the exact Core JSON names and types', () {
      final json = _config(strategy: BalancerStrategy.priority).toJson();
      expect(json['priority-order'], isEmpty);
      expect(json['priority-order'], isA<List<dynamic>>());
      expect(json['priority-failures'], 2);
      expect(json['priority-recoveries'], 2);
      expect(json['priority-probe-interval'], 15);
      expect(json['priority-standby-interval'], 120);
      expect(json['priority-recovery-interval'], 30);
      expect(json['priority-min-dwell'], 60);
      expect(json['priority-stability'], 120);
      expect(json['priority-all-down-interval'], 60);
      expect(json['priority-lookahead'], 2);
      for (final key in [
        'priority-failures',
        'priority-recoveries',
        'priority-probe-interval',
        'priority-standby-interval',
        'priority-recovery-interval',
        'priority-min-dwell',
        'priority-stability',
        'priority-all-down-interval',
        'priority-lookahead',
      ]) {
        expect(json[key], isA<int>(), reason: key);
      }
    });

    test('round-trip every value, including raw tags with a share-link suffix', () {
      const order = ['WG primary § 10', 'VLESS reserve § 2', 'WG reserve § 11'];
      final config = _config(
        strategy: BalancerStrategy.priority,
        priorityOrder: order,
        priorityFailures: 3,
        priorityRecoveries: 4,
        priorityProbeInterval: 20,
        priorityStandbyInterval: 90,
        priorityRecoveryInterval: 45,
        priorityMinDwell: 30,
        priorityStability: 180,
        priorityAllDownInterval: 75,
        priorityLookahead: 5,
      );
      final json = config.toJson();
      expect(json['priority-order'], order);
      expect('${json['priority-order']}', contains('§ 10'));
      expect(SingboxConfigOption.fromJson(json), config);

      final back = SingboxConfigOption.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(back.priorityOrder, order);
      expect(back.priorityFailures, 3);
      expect(back.priorityRecoveries, 4);
      expect(back.priorityProbeInterval, 20);
      expect(back.priorityStandbyInterval, 90);
      expect(back.priorityRecoveryInterval, 45);
      expect(back.priorityMinDwell, 30);
      expect(back.priorityStability, 180);
      expect(back.priorityAllDownInterval, 75);
      expect(back.priorityLookahead, 5);
    });

    test('leave every other strategy and default proxy as they were', () {
      for (final strategy in [
        BalancerStrategy.roundRobin,
        BalancerStrategy.consistentHash,
        BalancerStrategy.stickySession,
      ]) {
        final json = _config(strategy: strategy).toJson();
        expect(json['balancer-strategy'], strategy.key);
        expect(json['default-proxy'], 'balance');
        expect(json['priority-order'], isEmpty);
      }
    });
  });
}
