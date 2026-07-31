class LocalIdentity {
  const LocalIdentity({
    required this.id,
    required this.name,
    required this.platform,
  });

  final String id;
  final String name;
  final String platform;

  LocalIdentity copyWith({String? name}) {
    return LocalIdentity(id: id, name: name ?? this.name, platform: platform);
  }
}
