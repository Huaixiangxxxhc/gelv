enum EngineSnapshotExample {
  passJueju(
    id: 'pass_jueju',
    title: '登鹳雀楼',
    assetPath: 'assets/mock/engine/pass_jueju.json',
    sampleText: '白日依山尽，黄河入海流。欲穷千里目，更上一层楼。',
  ),
  passQijue(
    id: 'pass_qijue',
    title: '早发白帝城',
    assetPath: 'assets/mock/engine/pass_qijue.json',
    sampleText: '朝辞白帝彩云间，千里江陵一日还。两岸猿声啼不住，轻舟已过万重山。',
  ),
  passWulv(
    id: 'pass_wulv',
    title: '春望',
    assetPath: 'assets/mock/engine/pass_wulv.json',
    sampleText: '国破山河在，城春草木深。感时花溅泪，恨别鸟惊心。烽火连三月，家书抵万金。白头搔更短，浑欲不胜簪。',
  ),
  passQilv(
    id: 'pass_qilv',
    title: '客至',
    assetPath: 'assets/mock/engine/pass_qilv.json',
    sampleText:
        '舍南舍北皆春水，但见群鸥日日来。花径不曾缘客扫，蓬门今始为君开。盘飧市远无兼味，樽酒家贫只旧醅。肯与邻翁相对饮，隔篱呼取尽余杯。',
  ),
  failSanping(
    id: 'fail_sanping',
    title: '反例·三平尾',
    assetPath: 'assets/mock/engine/fail_sanping.json',
    sampleText: '春风入小楼，夜雨打红舟。举目望明月，夜雨连江清。',
  ),
  failGuping(
    id: 'fail_guping',
    title: '反例·孤平',
    assetPath: 'assets/mock/engine/fail_guping.json',
    sampleText: '春风入画楼，夜雨打红舟。欲问归期事，夜光映晚秋。',
  ),
  pendingDuoyin(
    id: 'pending_duoyin',
    title: '待确认·多音“看”',
    assetPath: 'assets/mock/engine/pending_duoyin.json',
    sampleText: '孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。',
  );

  const EngineSnapshotExample({
    required this.id,
    required this.title,
    required this.assetPath,
    required this.sampleText,
  });

  final String id;
  final String title;
  final String assetPath;
  final String sampleText;
}
