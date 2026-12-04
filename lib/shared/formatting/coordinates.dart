/// 坐标显示格式，照搬 `CoordinateFormatter.Format`：整数部分左侧补齐 4 位，小数最多 5 位并右侧补空格，
/// 配合等宽字体让数字对齐。
String formatCoordinate(double value) {
  final text = value.toStringAsFixed(5);
  final dot = text.indexOf('.');
  if (dot < 0) return text.padLeft(10);
  final integerPart = text.substring(0, dot).padLeft(4);
  final fractionPart = text
      .substring(dot + 1)
      .replaceFirst(RegExp(r'0+$'), '')
      .padRight(5);
  return '$integerPart.$fractionPart';
}

/// token 仅显示首尾 4 位。
String maskToken(String token) {
  final trimmed = token.trim();
  if (trimmed.length <= 8) return '***';
  return '${trimmed.substring(0, 4)}...${trimmed.substring(trimmed.length - 4)}';
}

/// 主页读数不需要原工具的对齐空格，只保留最多 5 位小数。
String formatUpTo5(double value) =>
    formatCoordinate(value).trim().replaceFirst(RegExp(r'\.$'), '');

typedef CoordinateTriple = ({double x, double y, double z});

/// Accepts plain triples and labeled triples copied from map tools.
CoordinateTriple? parseCoordinateTriple(String value) {
  final input = value
      .trim()
      .replaceAll(RegExp('[，、；]'), ',')
      .replaceAll('：', ':')
      .replaceAll('−', '-')
      .replaceFirst(RegExp(r'^[([{（]'), '')
      .replaceFirst(RegExp(r'[\])}）]$'), '')
      .trim();
  const number = r'[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?';
  final labeled = RegExp(
    r'([xyz])\s*[:=]?\s*('
    '$number)',
    caseSensitive: false,
  );
  double? x, y, z;
  if (RegExp(r'^[xyz]', caseSensitive: false).hasMatch(input)) {
    final axes = <String, double>{};
    var offset = 0;
    for (final match in labeled.allMatches(input)) {
      if (!RegExp(r'^[,\s]*$').hasMatch(input.substring(offset, match.start))) {
        return null;
      }
      final axis = match[1]!.toLowerCase();
      if (axes.containsKey(axis)) return null;
      axes[axis] = double.parse(match[2]!);
      offset = match.end;
    }
    if (input.substring(offset).trim().isNotEmpty) return null;
    x = axes['x'];
    y = axes['y'];
    z = axes['z'];
  } else {
    final values = input.split(RegExp(r'[,\s]+'));
    if (values.length != 3) return null;
    x = double.tryParse(values[0]);
    y = double.tryParse(values[1]);
    z = double.tryParse(values[2]);
  }
  if (x == null ||
      y == null ||
      z == null ||
      !x.isFinite ||
      !y.isFinite ||
      !z.isFinite) {
    return null;
  }
  return (x: x, y: y, z: z);
}
