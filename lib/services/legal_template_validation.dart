/// Finds explicit instructions to complete a legal draft before publication.
class LegalTemplateValidation {
  LegalTemplateValidation._();

  static final _brackets = RegExp(r'\[([^\]\r\n]+)\]');
  static final _instruction = RegExp(
    r'COMPLETE|CONFIRM|NOTICE|SELECT|PROVIDER|VERIFY|^X\s*(?:BUSINESS\s+)?(?:DAYS?|HRS?|HOURS?)$|^[_ .-]+$',
    caseSensitive: false,
  );

  static List<String> unresolvedMarkers(String body) {
    return _brackets
        .allMatches(body)
        .where((match) => _instruction.hasMatch(match.group(1)!.trim()))
        .map((match) => match.group(0)!)
        .toSet()
        .toList(growable: false);
  }
}
