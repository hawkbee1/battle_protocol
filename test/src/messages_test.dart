import 'dart:convert';

import 'package:battle_protocol/battle_protocol.dart';
import 'package:test/test.dart';

import '../helpers/message_samples.dart';

void main() {
  const binary = BinaryProtocolCodec();
  const json = JsonProtocolCodec();

  Map<String, Object?> jsonOf(HostMessage message) =>
      jsonDecode(json.encodeHostMessage(message)) as Map<String, Object?>;

  HostMessage viaBinary(HostMessage message) =>
      binary.decodeHostMessage(binary.encodeHostMessage(message));

  group('the view of a section', () {
    late SectionView view;

    setUp(() => view = sampleHostMessages['section_view']! as SectionView);

    test('MAP-08 carries the whole delta layer, in order', () {
      final decoded = viaBinary(view) as SectionView;

      expect(decoded.world, equals(view.world));
      expect(decoded.world.map((e) => e.runtimeType), [
        StructureBuilt,
        ObjectDamaged,
        ObjectDestroyed,
        CraterDug,
      ]);
    });

    test("decision 265 a unit of no section is its team's: the HQ", () {
      final hqs = [
        for (final unit in view.units)
          if (unit.isTeamOwned) unit.unitType,
      ];

      expect(hqs, equals(['hq', 'hq']));
      expect(view.units.first.isTeamOwned, isFalse);
    });

    test('MAP-29 decision 21 a unit of another section, allied or not, '
        'carries no private state', () {
      final units = jsonOf(view)['units']! as List<Object?>;
      final others = [
        for (final unit in units.cast<Map<String, Object?>>())
          if (unit.containsKey('section') && unit['section'] != 's-1c9e') unit,
      ];

      expect(others, isNotEmpty);
      for (final unit in others) {
        expect(unit, isNot(contains('private')));
      }
    });

    test('MAP-49 decision 232 carries the relics', () {
      final decoded = viaBinary(view) as SectionView;

      expect(decoded.relics.map((r) => r.relicId), ['relic-3', 'relic-4']);
      expect(decoded.relics.last.owner, isNull);
    });

    group('decision 265 the HQs among the units', () {
      UnitView hqOf(SectionView view, String team) =>
          view.units.singleWhere((u) => u.unitId == 'hq-$team');

      test("its own team's HQ has no section and carries its AP", () {
        final hq = hqOf(viaBinary(view) as SectionView, 'team-red');

        expect(hq.sectionId, isNull);
        expect(hq.unitType, equals('hq'));
        expect(hq.private?.ap, isNotNull);
      });

      test('decision 237 an enemy HQ carries no private state, and its '
          'move, its start and its end (decision 236)', () {
        final hq = hqOf(viaBinary(view) as SectionView, 'team-blue');

        expect(hq.sectionId, isNull);
        expect(hq.private, isNull);
        expect(hq.movingUntil, equals(const Duration(hours: 8, seconds: 3)));
        expect(hq.movingFrom, equals(Position.metres(5000, 48480, 12.25)));
        expect(hq.movingSince, equals(const Duration(hours: 4, seconds: 3)));
      });

      test('a team-owned unit leaves out its section in JSON', () {
        final units = jsonOf(view)['units']! as List<Object?>;
        final hqs = [
          for (final unit in units.cast<Map<String, Object?>>())
            if (unit['unit_type'] == 'hq') unit,
        ];

        expect(hqs, hasLength(2));
        for (final hq in hqs) {
          expect(hq, isNot(contains('section')));
        }
      });
    });

    test('RELIC-16 carries the victory countdown', () {
      final decoded = viaBinary(view) as SectionView;

      expect(
        decoded.hold,
        const HoldView(
          team: 'team-red',
          since: Duration(hours: 4),
          winsAt: Duration(hours: 28),
        ),
      );
    });

    test('stack decision 8 carries an AP pool with its rate, so the client '
        'computes AP between updates', () {
      final unit = (viaBinary(view) as SectionView).units.first;

      expect(unit.private!.ap.perHour, equals(1));
      expect(unit.private!.ap.at, equals(const Duration(hours: 5, seconds: 1)));
    });

    test('MAP-31 carries the weather, which every section knows', () {
      final decoded = viaBinary(view) as SectionView;

      expect(decoded.weather, equals('rain'));
      expect(jsonOf(view)['weather'], equals('rain'));
    });

    test('MAP-27 an own unit carries how far it sees, for its section '
        'only: a unit seen carries nothing of it (decision 237)', () {
      final units = (viaBinary(view) as SectionView).units;
      final seen = units.where((unit) => unit.private == null);

      expect(units.first.private!.sightRangeM, equals(60));
      expect(seen, isNotEmpty);
      expect(
        jsonOf(view).toString().split('sight_range_m').length - 1,
        equals(units.where((unit) => unit.private != null).length),
      );
    });

    test('Q-CBT-41 an own unit carries its orders that wait for its weapon, '
        'with when each runs', () {
      final units = (viaBinary(view) as SectionView).units;
      final waiting = units.expand((unit) => unit.private?.waiting ?? []);

      expect(
        waiting,
        equals([
          const WaitingOrder(
            seq: 412,
            order: Fire(unitId: 'u-rifle-4', targetId: 'u-tank-2'),
            until: Duration(hours: 5, seconds: 12),
          ),
        ]),
      );
      expect(units.first.private!.waiting, isEmpty);
    });

    test('RELIC-05 Q-REL-17 a relic carries the capture pot of the '
        "section's team while it fills", () {
      final relics = (viaBinary(view) as SectionView).relics;
      final update = viaBinary(sampleHostMessages['tick_update']!);

      expect(relics.first.capture, isNull);
      expect(relics.last.capture, equals(const CaptureView(ap: 25, potAp: 50)));
      expect(
        (update as TickUpdate).relics.single.capture,
        equals(const CaptureView(ap: 45, potAp: 50)),
      );
    });
  });

  group('the update of a tick', () {
    test('COMBAT-57 decision 234 a hit by an unseen shooter names the unit '
        'hit and the damage, not the shooter', () {
      final tick = sampleHostMessages['tick_unseen_hit']! as TickUpdate;
      final encoded = json.encodeHostMessage(tick);

      expect(viaBinary(tick), equals(tick));
      expect(encoded, isNot(contains('attacker')));
      expect(encoded, isNot(contains('u-enemy')));
      expect(encoded, isNot(contains('friendly')));
      expect((viaBinary(tick) as TickUpdate).unseenHits.single.damage, 12);
    });

    test('COMBAT-58 decision 237 a shot whose outcome the section does not '
        'see shows the shooter firing, with no target and no hit or miss', () {
      final tick = sampleHostMessages['tick_update']! as TickUpdate;
      final fired =
          (jsonOf(tick)['fired']! as List<Object?>).single!
              as Map<String, Object?>;

      expect(viaBinary(tick), equals(tick));
      expect(fired.keys, {'attacker', 'section', 'weapon', 'shots', 'impacts'});
      expect(fired, isNot(contains('hit')));
      expect(fired, isNot(contains('hits')));
    });

    test('MAP-31 an update carries the weather only when it changed', () {
      final changed = sampleHostMessages['tick_weather_changed']! as TickUpdate;

      expect((viaBinary(changed) as TickUpdate).weather, equals('fog'));
      expect(
        (viaBinary(
          const TickUpdate(at: Duration(seconds: 1)),
        ) as TickUpdate).weather,
        isNull,
      );
    });

    test('stack decision 3 a unit that stands still sends nothing: an empty '
        'tick holds only its time', () {
      const tick = TickUpdate(at: Duration(seconds: 1));

      expect(viaBinary(tick), equals(tick));
      expect(binary.encodeHostMessage(tick), hasLength(lessThan(20)));
    });
  });

  group('alerts', () {
    test('RELIC-10 decision 233 an alert names the relic, its new owner and '
        'when it changed owner, for players who connect later', () {
      final alert = sampleHostMessages['relic_alert']! as RelicAlert;

      expect(viaBinary(alert), equals(alert));
      expect(jsonOf(alert), {
        'v': 3,
        'type': 'relic_alert',
        'at_us': const Duration(hours: 5, minutes: 12).inMicroseconds,
        'relic': 'relic-3',
        'team': 'team-blue',
      });
    });
  });

  group('the manager notice', () {
    test('HQ-05 names the manager of the team, or none, in both encodings', () {
      for (final name in ['manager_notice', 'manager_notice_none']) {
        final notice = sampleHostMessages[name]! as ManagerNotice;

        expect(viaBinary(notice), equals(notice));
        expect(
          json.decodeHostMessage(json.encodeHostMessage(notice)),
          equals(notice),
        );
      }
      expect(jsonOf(sampleHostMessages['manager_notice']!), {
        'v': 3,
        'type': 'manager_notice',
        'account': 'a-5d21',
      });
    });
  });

  group('the roster', () {
    late Roster roster;

    setUp(() => roster = sampleHostMessages['roster']! as Roster);

    test('ECO-04 ECO-05 COMBAT-27 lists the unit types and the weapons with '
        'their prices, in the host order, in both encodings', () {
      expect(viaBinary(roster), equals(roster));
      expect(
        json.decodeHostMessage(json.encodeHostMessage(roster)),
        equals(roster),
      );
      expect(jsonOf(roster), {
        'v': 3,
        'type': 'roster',
        'units': [
          {
            'unit_type': 'soldier',
            'category': 'soldier',
            'price': 100,
            'weapons': ['rifle', 'machine_gun'],
          },
          {
            'unit_type': 'radio',
            'category': 'radio',
            'price': 100,
            'weapons': <String>[],
          },
          {
            'unit_type': 'test_unit',
            'category': 'soldier',
            'price': 0,
            'weapons': ['rifle', 'machine_gun', 'anti_tank', 'mortar'],
          },
        ],
        'weapons': [
          {'weapon': 'rifle', 'price': 100},
          {'weapon': 'machine_gun', 'price': 100},
          {'weapon': 'anti_tank', 'price': 100},
        ],
      });
    });

    test('decision 237 carries nothing of any section: no unit, section or '
        'position', () {
      final text = json.encodeHostMessage(roster);

      expect(text, isNot(contains('section')));
      expect(text, isNot(contains('position')));
      expect(text, isNot(contains('unit_id')));
    });

    test('an empty roster is a message of its own', () {
      const empty = Roster(units: [], weapons: []);

      expect(viaBinary(empty), equals(empty));
    });
  });

  group('client messages', () {
    test('AI-03 an AI agent signs in and sends commands with the same '
        'messages as a player: only its credential differs', () {
      final player = sampleClientMessages['sign_in']! as SignIn;
      final agent = sampleClientMessages['sign_in_api_key']! as SignIn;

      expect(player.kind, CredentialKind.jwt);
      expect(agent.kind, CredentialKind.apiKey);
      for (final message in [player, agent]) {
        expect(
          json.decodeClientMessage(json.encodeClientMessage(message)),
          equals(message),
        );
      }
    });

    test('AI-05 decision 162 a command a client sends carries no origin nor '
        'sequence number: the host sets them', () {
      final send = sampleClientMessages['send_command']! as SendCommand;
      final encoded =
          jsonDecode(json.encodeClientMessage(send)) as Map<String, Object?>;
      final command = encoded['command']! as Map<String, Object?>;

      expect(command, isNot(contains('origin')));
      expect(command, isNot(contains('seq')));
      expect(encoded['request'], 4096);
    });
  });

  group(SignIn, () {
    test('hides its credential when printed', () {
      const signIn = SignIn(
        battleId: 'b-1',
        kind: CredentialKind.apiKey,
        credential: 'btk_secret',
      );

      expect(signIn.toString(), isNot(contains('btk_secret')));
      expect(signIn.toString(), contains('b-1'));
    });
  });

  group('decision 249 the log messages', () {
    test('compare by their values, and ask from the start by default', () {
      expect(const LogRequest().from, 0);
      expect(const LogRequest(from: 3), const LogRequest(from: 3));
      expect(const LogRequest(from: 3), isNot(equals(const LogRequest())));
      expect(
        const LogReply(from: 0, total: 1, lines: 'x'),
        const LogReply(from: 0, total: 1, lines: 'x'),
      );
    });
  });

  group('messages without fields', () {
    test('are equal and hash alike', () {
      expect(const ResyncRequest().hashCode, const ResyncRequest().hashCode);
      expect(const Heartbeat().hashCode, const Heartbeat().hashCode);
      expect(const Heartbeat(), isNot(equals(const ResyncRequest())));
    });
  });
}
