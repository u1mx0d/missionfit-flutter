/// Kademeler: 5 kademe × III-II-I = 15 basamak, basamak başına 100 puan, puan 0–1500.
library;

enum RankTier { bronze, silver, gold, platinum, diamond }

const rankTierNames = {
  RankTier.bronze: 'Bronz',
  RankTier.silver: 'Gümüş',
  RankTier.gold: 'Altın',
  RankTier.platinum: 'Platin',
  RankTier.diamond: 'Elmas',
};

const maxRankScore = 1500;
const _roman = {3: 'III', 2: 'II', 1: 'I'};

class TierScore {
  const TierScore._(this.score, this.tier, this.division, this.progressInDivision, this.index);

  factory TierScore.fromScore(int raw) {
    final score = raw.clamp(0, maxRankScore);
    final index = score ~/ 100 > 14 ? 14 : score ~/ 100;
    final progress = index == 14 ? (score - 1400) / 100 : (score % 100) / 100;
    return TierScore._(score, RankTier.values[index ~/ 3], 3 - index % 3, progress, index);
  }

  final int score;
  final RankTier tier;

  /// 3, 2 ya da 1 (III → I yükselir).
  final int division;

  /// Basamak içindeki ilerleme 0..1.
  final double progressInDivision;

  /// 0 (Bronz III) .. 14 (Elmas I).
  final int index;

  String get label => '${rankTierNames[tier]} ${_roman[division]}';

  @override
  bool operator ==(Object other) => other is TierScore && other.score == score;

  @override
  int get hashCode => score.hashCode;

  @override
  String toString() => 'TierScore($score, $label)';
}
