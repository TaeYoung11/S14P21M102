void main() {
  final testCases = [
    '2:2:221:222@2825899:1:44:70', // Missing prefix
    '12018:1:-1:-1',              // Missing prefix and @
    '126:37@3:2:310:329',         // Correct
    '0:0@12018:1:-1:-1',          // Correct
    '@12018:1:-1:-1',             // Starts with @ (edge case)
  ];

  for (final mapObject in testCases) {
    String formatted = mapObject.trim();
    if (!formatted.contains('@')) {
      formatted = '0:0@$formatted';
    } else {
      final firstPart = formatted.split('@').first;
      if (firstPart.split(':').length > 2 || firstPart.isEmpty) {
        formatted = '0:0@$formatted';
      }
    }
    print('Original: $mapObject');
    print('Formatted: $formatted');
    print('---');
  }
}
