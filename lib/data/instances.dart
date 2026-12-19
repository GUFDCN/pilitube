/// 预置公共实例（随时可能失效，建议以官方列表为准自行增删，或使用设置页的“自定义”入口）
/// - Piped 实例列表：https://piped-instances.kavin.rocks/
/// - Invidious 实例列表：https://api.invidious.io/
class InstanceOption {
  const InstanceOption(this.name, this.url);

  final String name;
  final String url;
}

const List<InstanceOption> kPipedInstances = [
  InstanceOption('kavin.rocks', 'https://pipedapi.kavin.rocks'),
  InstanceOption('adminforge.de', 'https://pipedapi.adminforge.de'),
  InstanceOption('private.coffee', 'https://pipedapi.private.coffee'),
  InstanceOption('drgns.space', 'https://pipedapi.drgns.space'),
  InstanceOption('reallyaweso.me', 'https://pipedapi.reallyaweso.me'),
];

const List<InstanceOption> kInvidiousInstances = [
  InstanceOption('yewtu.be', 'https://yewtu.be'),
  InstanceOption('inv.nadeko.net', 'https://inv.nadeko.net'),
  InstanceOption('invidious.nerdvpn.de', 'https://invidious.nerdvpn.de'),
  InstanceOption('iv.melmac.space', 'https://iv.melmac.space'),
];
