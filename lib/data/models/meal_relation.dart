/// Meal timing instruction for a prescribed medicine.
enum MealRelation {
  beforeMeal(
    apiValue: 'before_meal',
    label: 'Before Meal',
    banglaLabel: 'খাবার আগে',
  ),
  afterMeal(
    apiValue: 'after_meal',
    label: 'After Meal',
    banglaLabel: 'খাবার পরে',
  ),
  anytime(
    apiValue: 'anytime',
    label: 'Anytime',
    banglaLabel: 'যেকোনো সময়',
  );

  const MealRelation({
    required this.apiValue,
    required this.label,
    required this.banglaLabel,
  });

  final String apiValue;
  final String label;
  final String banglaLabel;

  static MealRelation fromApiValue(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'before_meal' => MealRelation.beforeMeal,
      'after_meal' => MealRelation.afterMeal,
      'anytime' => MealRelation.anytime,
      _ => MealRelation.anytime,
    };
  }
}
