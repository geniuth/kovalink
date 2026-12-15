String get keyA => 'a' * 64;
String get keyB => 'b' * 64;
String get revisionA => 'c' * 64;
String get revisionB => 'd' * 64;
String get fingerprintA => 'SHA256:${'A' * 43}';
Map<String, Object?> keyFixture({String? id, int occurrences = 2}) => {
  'id': id ?? keyA,
  'fingerprint': fingerprintA,
  'type': 'ssh-ed25519',
  'comment': 'Review fixture / restricted laptop',
  'restricted': true,
  'occurrences': occurrences,
};
Map<String, Object?> listingFixture({
  bool last = false,
  bool empty = false,
  bool canChange = true,
  bool removal = false,
  bool absent = false,
}) => {
  'keyManagementSupported': true,
  'revision': removal ? revisionB : revisionA,
  'keys': empty
      ? <Object>[]
      : [
          if (!removal) keyFixture(),
          if (!last) keyFixture(id: keyB, occurrences: 1),
        ],
  'unreadableLines': 1,
  'canChange': canChange,
  'ssh': {'enabled': true, 'user': 'comma'},
  if (removal) 'changed': {'removed': absent ? 0 : 2, 'alreadyAbsent': absent},
};
