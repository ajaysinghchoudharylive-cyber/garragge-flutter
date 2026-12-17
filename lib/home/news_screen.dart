import 'package:carsbuzz/home/dashboard_repository.dart';
import 'package:carsbuzz/home/news_categories.dart';
import 'package:carsbuzz/widgets/app_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key});

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  bool _loading = true;
  bool _error = false;
  List<NewsItem> _news = [];
  NewsCategory _selected = newsCategories.first;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final news = await DashboardRepository.fetchNews();
      if (!mounted) return;
      setState(() {
        _news = news;
        if (!availableNewsCategories(news).any((category) => category.id == _selected.id)) {
          _selected = newsCategories.first;
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  Future<void> _open(NewsItem news) async {
    try {
      if (await launchUrl(Uri.parse(news.articleUrl), mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The device may not have a browser available.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the article.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = availableNewsCategories(_news);
    final filtered = _news.where(_selected.matches).toList();
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: const Row(children: [
          Text('Latest Car News'),
          SizedBox(width: 8),
          _Badge(text: 'Updated Daily', color: Color(0xFFE6F4EA), textColor: Color(0xFF0D9488)),
        ]),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Could not load news.'),
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ]))
              : Column(children: [
                  if (categories.isNotEmpty)
                    SizedBox(
                      height: 46,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final category in categories)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(category.title),
                                selected: _selected.id == category.id,
                                showCheckmark: false,
                                selectedColor: category.color,
                                labelStyle: TextStyle(
                                  color: _selected.id == category.id ? Colors.white : const Color(0xFF334155),
                                ),
                                onSelected: (_) => setState(() => _selected = category),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: filtered.isEmpty
                          ? ListView(children: const [
                              SizedBox(height: 110),
                              Center(child: Text('No news available right now.')),
                            ])
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                              itemCount: filtered.length,
                              itemBuilder: (_, index) => index == 0
                                  ? _featured(filtered[index])
                                  : _row(filtered[index]),
                            ),
                    ),
                  ),
                ]),
    );
  }

  Widget _featured(NewsItem item) {
    final category = item.categoryId?.toLowerCase() ?? '';
    final categoryTitle = category.contains('expert') || category.contains('review')
        ? 'Expert Review'
        : category.contains('tips')
            ? 'Car Tips'
            : category.contains('ev')
                ? 'EV News'
                : category.contains('industry')
                    ? 'Industry News'
                    : category.contains('launch')
                        ? 'New Launch'
                        : 'Car News';
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: () => _open(item),
        child: SizedBox(
          height: 220,
          child: Stack(fit: StackFit.expand, children: [
            AppNetworkImage(item.imageUrl, fit: BoxFit.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xE6000000)],
                ),
              ),
            ),
            Positioned(
              top: 14, left: 14,
              child: _Badge(text: categoryTitle, color: const Color(0xFF2563EB), textColor: Colors.white),
            ),
            if (item.rating?.trim().isNotEmpty == true)
              Positioned(
                top: 14, right: 14,
                child: _Badge(text: item.rating!, color: const Color(0xA0000000), textColor: const Color(0xFFFACC15)),
              ),
            Positioned(
              left: 14, right: 54, bottom: 14,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
                if (item.summary?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 4),
                  Text(item.summary!, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 12)),
                ],
              ]),
            ),
            const Positioned(
              right: 14, bottom: 14,
              child: CircleAvatar(backgroundColor: Colors.white, radius: 18,
                  child: Icon(Icons.arrow_forward, color: Color(0xFF0F172A), size: 20)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _row(NewsItem item) {
    final author = item.authorId?.trim();
    final duration = item.duration?.trim();
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(item),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 120, height: 85,
                child: Stack(fit: StackFit.expand, children: [
                  AppNetworkImage(item.imageUrl, fit: BoxFit.cover),
                  if (duration != null && duration.isNotEmpty)
                    Positioned(left: 6, bottom: 6, child: _Badge(
                      text: '▶ $duration', color: const Color(0xC0000000), textColor: Colors.white,
                    )),
                ]),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              if (item.summary?.trim().isNotEmpty == true)
                Text(item.summary!, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFF64748B), fontSize: 12)),
              const SizedBox(height: 6),
              Text('${author == null || author.isEmpty ? 'Garagge Expert' : author}'
                  '${item.publishedAtText?.isNotEmpty == true ? ' · ${item.publishedAtText}' : ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF64748B), fontSize: 11)),
            ])),
            const Icon(Icons.chevron_right, color: Color(0xFF0F172A)),
          ]),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  final Color textColor;
  const _Badge({required this.text, required this.color, required this.textColor});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(color: textColor, fontSize: 10, fontWeight: FontWeight.bold)),
      );
}
