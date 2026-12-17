import 'package:carsbuzz/home/dashboard_repository.dart';
import 'package:flutter/material.dart';

class NewsCategory {
  final String id;
  final String title;
  final Color color;
  final List<String> aliases;

  const NewsCategory(this.id, this.title, this.color, [this.aliases = const []]);

  bool matches(NewsItem item) {
    if (id == 'ALL') return true;
    final cat = item.categoryId?.trim().toLowerCase();
    if (cat == null || cat.isEmpty) return false;
    return cat == id.toLowerCase() || aliases.any((a) => cat.contains(a.toLowerCase()));
  }
}

const newsCategories = [
  NewsCategory('ALL', 'All News', Color(0xFF2563EB)),
  NewsCategory('cat_car_tips', 'Car Tips', Color(0xFF059669), ['tips', 'car_tips']),
  NewsCategory('cat_ev_news', 'EV News', Color(0xFF0284C7), ['ev', 'ev_news']),
  NewsCategory('cat_expert_reviews', 'Expert Reviews', Color(0xFF6D28D9), ['expert_reviews', 'reviews']),
  NewsCategory('cat_industry', 'Industry News', Color(0xFF1E293B), ['industry']),
  NewsCategory('cat_new_launches', 'New Launches', Color(0xFFEA580C), ['launches', 'new_launches']),
  NewsCategory('cat_user_reviews', 'User Reviews', Color(0xFFE11D48), ['user_reviews']),
];

List<NewsCategory> availableNewsCategories(List<NewsItem> news) =>
    newsCategories.where((category) => news.any(category.matches)).toList();
