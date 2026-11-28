import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/proxy/keep_top/keep_top.dart';
import 'package:hiddify/features/settings/data/priority_order.dart';

void main() {
  group('reconcilePriorityOrder', () {
    test('keeps the saved order of the proxies still in the profile', () {
      expect(reconcilePriorityOrder(['a', 'b', 'c'], ['c', 'a', 'b']), ['a', 'b', 'c']);
    });

    test('drops a proxy that is no longer in the profile without moving the others', () {
      expect(reconcilePriorityOrder(['a', 'gone', 'b', 'c'], ['a', 'b', 'c', 'd']), ['a', 'b', 'c', 'd']);
      expect(reconcilePriorityOrder(['a', 'b', 'c'], ['a', 'c']), ['a', 'c']);
    });

    test('appends new proxies in the profile order, without disturbing the saved order', () {
      expect(reconcilePriorityOrder(['b', 'a'], ['a', 'b', 'c', 'd']), ['b', 'a', 'c', 'd']);
      expect(reconcilePriorityOrder([], ['a', 'b', 'c']), ['a', 'b', 'c'], reason: 'empty is the profile order');
    });

    test('keeps a repeated saved tag once', () {
      expect(reconcilePriorityOrder(['a', 'b', 'a'], ['a', 'b']), ['a', 'b']);
    });

    test('keeps an exact mixed WireGuard and VLESS order, even when the profile lists VLESS first', () {
      // core/profile_parser.dart builds outbounds (VLESS) before endpoints (WireGuard)
      final profileOrder = ['vless-a § 1', 'wg-b § 2', 'wg-a § 3', 'wg-c § 4'];
      const saved = ['wg-b § 2', 'vless-a § 1', 'wg-a § 3'];
      expect(reconcilePriorityOrder(saved, profileOrder), ['wg-b § 2', 'vless-a § 1', 'wg-a § 3', 'wg-c § 4']);
    });

    test('keeps every member when the available list is the whole multi-profile group order', () {
      final groupOrder = [
        'Finka-orange · vless § a',
        'sex · wg § b',
      ];
      expect(reconcilePriorityOrder(groupOrder, groupOrder), groupOrder);
      expect(reconcilePriorityOrder(groupOrder.reversed.toList(), groupOrder), groupOrder.reversed.toList());
    });

    test('a renamed display name does not replace the stored raw tag', () {
      // the display name is not an identity: only the raw Core tag is
      final available = ['new name § 12', 'other § 13'];
      expect(reconcilePriorityOrder(['old name § 12'], available), available);
      expect(reconcilePriorityOrder(['other § 13', 'new name § 12'], available), ['other § 13', 'new name § 12']);
    });
  });

  test('profileProxies keeps the exact Core tags, including share-link numbering', () {
    final config = jsonEncode({
      'outbounds': [
        {'type': 'vless', 'tag': 'VLESS one § 1'},
        {'type': 'vless', 'tag': 'VLESS two § 2'},
        {'type': 'direct', 'tag': 'direct'},
        {'type': 'selector', 'tag': 'select'},
        {'type': 'vless', 'tag': 'hidden §hide§'},
      ],
      'endpoints': [
        {'type': 'wireguard', 'tag': 'WG one § 3'},
      ],
    });
    final proxies = profileProxies(config);
    expect([for (final p in proxies) p.tag], ['VLESS one § 1', 'VLESS two § 2', 'WG one § 3']);
    expect([for (final p in proxies) p.type], ['vless', 'vless', 'wireguard']);
  });
}
