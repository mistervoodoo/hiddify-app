import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/priority_profiles/data/priority_group_builder.dart';

Map<String, dynamic> _proxy(String type, String tag, {Map<String, dynamic>? extra}) => {
  'type': type,
  'tag': tag,
  'server': '127.0.0.1',
  'server_port': 443,
  ...?extra,
};

Map<String, dynamic> _wireguard(String tag) => {
  'type': 'wireguard',
  'tag': tag,
  'address': ['172.16.0.2/32'],
  'private_key': 'YNXtAzepDqRv9H52osJVDQnznT5AL11eGFTK9ZPVtWU=',
  'peers': [
    {
      'address': '127.0.0.1',
      'port': 51820,
      'public_key': 'Z1XXLsKYkYxuiYjJIkRvtIKFepCYHTgON+GwPq7SOV4=',
      'allowed_ips': ['0.0.0.0/0'],
    },
  ],
};

PriorityGroupSource _source(String id, String name, Map<String, dynamic> config) =>
    PriorityGroupSource(id: id, name: name, config: jsonEncode(config));

void main() {
  group('buildPriorityGroup', () {
    test('imports only the proxies of each profile, in order, outbounds then endpoints', () {
      final vless = _source(
        'a',
        'VPS',
        {
          'outbounds': [
            _proxy('vless', 'A1', extra: {'uuid': '11111111-1111-1111-1111-111111111111'}),
            {'type': 'selector', 'tag': 'select', 'outbounds': ['A1']},
            {'type': 'direct', 'tag': 'direct'},
            {'type': 'vless', 'tag': 'A2', 'uuid': '22222222-2222-2222-2222-222222222222'},
          ],
          'endpoints': [_wireguard('WG')],
          'inbounds': [
            {'type': 'tun', 'tag': 'tun-in'},
          ],
          'dns': {
            'servers': [
              {'tag': 'dns', 'address': '1.1.1.1'},
            ],
          },
          'route': {
            'rules': [
              {'action': 'sniff'},
            ],
          },
        },
      );
      final other = _source(
        'b',
        'Backup',
        {
          'outbounds': [_proxy('trojan', 'B1', extra: {'password': 'secret'})],
        },
      );

      final build = buildPriorityGroup([vless, other]);
      final config = jsonDecode(build.config) as Map<String, dynamic>;

      expect(config.keys, unorderedEquals(['outbounds', 'endpoints']));
      final outbounds = (config['outbounds'] as List).cast<Map<String, dynamic>>();
      final endpoints = (config['endpoints'] as List).cast<Map<String, dynamic>>();
      expect(outbounds.map((e) => e['tag']), [
        'VPS · A1 § a',
        'VPS · A2 § a',
        'Backup · B1 § b',
      ]);
      expect(endpoints.single['tag'], 'VPS · WG § a');
      expect(endpoints.single['type'], 'wireguard');

      // the merged order names the outbounds first, then the endpoints, exactly as the core lists
      // them for a profile: priority-order has to be explicit or the two would be reordered.
      expect(build.tags, ['VPS · A1 § a', 'VPS · A2 § a', 'VPS · WG § a', 'Backup · B1 § b']);
      expect(build.profileIds, {
        'VPS · A1 § a': 'a',
        'VPS · A2 § a': 'a',
        'VPS · WG § a': 'a',
        'Backup · B1 § b': 'b',
      });
      expect(build.proxyNames['VPS · A1 § a'], 'A1');
    });

    test('renames a detour to another proxy of the same profile, and drops one it can not follow', () {
      final first = _source(
        'a',
        'One',
        {
          'outbounds': [
            _proxy('vless', 'hop'),
            _proxy('vless', 'through', extra: {'detour': 'hop'}),
            _proxy('vless', 'outside', extra: {'detour': 'app-hidden', 'domain_resolver': 'dns'}),
          ],
        },
      );
      final second = _source(
        'b',
        'Two',
        {
          'outbounds': [_proxy('vless', 'hop', extra: {'uuid': '22222222-2222-2222-2222-222222222222'})],
        },
      );

      final build = buildPriorityGroup([first, second]);
      final config = jsonDecode(build.config) as Map<String, dynamic>;
      final outbounds = (config['outbounds'] as List).cast<Map<String, dynamic>>();
      expect(outbounds[1]['detour'] as String?, 'One · hop § a');
      expect(outbounds[2].containsKey('detour'), isFalse);
      expect(outbounds[2].containsKey('domain_resolver'), isFalse);
      // a detour never crosses into another profile
      expect(outbounds[1]['detour'] as String?, isNot('One · hop § b'));
    });

    test('keeps names readable and tags unique when two profiles share a proxy name', () {
      final one = _source('a', 'Same', {
        'outbounds': [_proxy('vless', 'node')],
      });
      final two = _source('b', 'Same', {
        'outbounds': [_proxy('vless', 'node')],
      });

      final build = buildPriorityGroup([one, two]);
      expect(build.tags.toSet(), hasLength(2));
      expect(build.tags, ['Same · node § a', 'Same · node § b']);
    });

    test('numbers repeated names inside one profile', () {
      final source = _source('a', 'Profile', {
        'outbounds': [_proxy('vless', 'node § 1'), _proxy('vless', 'node § 2')],
      });

      final build = buildPriorityGroup([source]);
      expect(build.proxyNames.values, ['node', 'node (2)']);
      expect(build.tags.toSet(), hasLength(2));
    });

    test('leaves the saved profiles untouched', () {
      final saved = {
        'outbounds': [
          _proxy('vless', 'node', extra: {'detour': 'other'}),
        ],
      };
      final before = jsonEncode(saved);
      final build = buildPriorityGroup([_source('a', 'One', saved)]);

      expect(jsonEncode(saved), before);
      expect(build.config, isNot(contains('"tag":"node"')));
      expect(build.config, contains('One · node § a'));
    });

    test('takes a profile once even when it is chosen twice', () {
      final source = _source('a', 'One', {
        'outbounds': [_proxy('vless', 'node')],
      });
      final build = buildPriorityGroup([source, source]);
      expect(build.tags, hasLength(1));
    });

    test('fails clearly when a profile has no proxy or can not be read', () {
      expect(
        () => buildPriorityGroup([
          _source('a', 'Empty', {
            'outbounds': [
              {'type': 'selector', 'tag': 'select', 'outbounds': []},
            ],
          }),
        ]),
        throwsA(isA<PriorityGroupFailure>()),
      );
      expect(
        () => buildPriorityGroup([const PriorityGroupSource(id: 'a', name: 'Broken', config: '{not json')]),
        throwsA(isA<PriorityGroupFailure>()),
      );
    });
  });
}
