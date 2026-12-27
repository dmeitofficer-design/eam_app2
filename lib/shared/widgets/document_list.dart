// lib/shared/widgets/document_list.dart
//
// The Challans and Bills lists: summary and New button, search, one row of
// filters, then one card of rows per month.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/design_type.dart';
import '../../core/widgets/error_state_widget.dart';
import 'design_kit.dart';

const tabularFigures = [FontFeature.tabularFigures()];

typedef DocFilter = ({String label, bool selected, VoidCallback onTap});

class DocumentListView<T> extends StatefulWidget {
  const DocumentListView({
    super.key,
    required this.title,
    required this.note,
    required this.actions,
    required this.searchHint,
    required this.onSearch,
    required this.filters,
    required this.items,
    required this.dateOf,
    required this.rowBuilder,
    required this.emptyText,
    required this.error,
    required this.onRetry,
    required this.onRefresh,
  });

  /// The figure on top, and what it is about.
  final String title;
  final String note;
  final List<Widget> actions;
  final String searchHint;
  final ValueChanged<String> onSearch;
  final List<DocFilter> filters;

  /// Newest first; null while loading.
  final List<T>? items;
  final DateTime Function(T) dateOf;

  /// Gets the date as text, without the year: the month heading has it.
  final Widget Function(T, String date) rowBuilder;
  final String emptyText;
  final String? error;
  final VoidCallback onRetry;
  final RefreshCallback onRefresh;

  @override
  State<DocumentListView<T>> createState() => _DocumentListViewState<T>();
}

class _DocumentListViewState<T> extends State<DocumentListView<T>> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _searched(String v) {
    setState(() {}); // shows or hides the clear button
    widget.onSearch(v);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final hPad = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint ? AppSpacing.xl : AppSpacing.md;
    final items = w.items;
    return Scaffold(
      backgroundColor: AppColors.surface0,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  HiddenWhileTyping(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              Text(
                                w.title,
                                style: DesignType.elms(22, DesignInk.primary, FontWeight.w600)
                                    .copyWith(fontFeatures: tabularFigures),
                              ),
                              Text(w.note, style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w400)),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        ...w.actions,
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: _search,
                    onChanged: _searched,
                    style: designFieldText,
                    decoration: InputDecoration(
                      hintText: w.searchHint,
                      hintStyle: DesignType.elms(15, DesignInk.subtitle, FontWeight.w400),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: AppRadius.inputField,
                        borderSide: BorderSide(color: DesignLook.link, width: 1.5),
                      ),
                      prefixIcon: Icon(Icons.search_rounded, color: DesignInk.subtitle, size: 20),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded, size: 20),
                              color: DesignInk.subtitle,
                              onPressed: () {
                                _search.clear();
                                _searched('');
                              },
                            ),
                    ),
                  ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: AppSpacing.xxs),
              child: Row(
                spacing: AppSpacing.xs,
                children: [
                  for (final f in w.filters)
                    ChoiceChip(
                      label: Text(f.label),
                      labelStyle:
                          DesignType.elms(14, f.selected ? DesignLook.link : DesignInk.primary, FontWeight.w500),
                      selected: f.selected,
                      showCheckmark: false,
                      backgroundColor: AppColors.surface0,
                      selectedColor: AppColors.accentSurface,
                      side: BorderSide(
                        color: f.selected ? DesignLook.link : DesignInk.primary.withValues(alpha: 0.24),
                      ),
                      shape: const StadiumBorder(),
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        f.onTap();
                      },
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: DesignLook.hairline),
            Expanded(
              child: w.error != null
                  ? ErrorStateWidget(rawError: w.error!, onRetry: w.onRetry)
                  : items == null
                      ? Center(child: CircularProgressIndicator(color: DesignLook.link))
                      : RefreshIndicator(
                          color: DesignLook.link,
                          backgroundColor: AppColors.surface1,
                          onRefresh: w.onRefresh,
                          child: items.isEmpty ? _empty() : _list(items, hPad),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty() => CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text(widget.emptyText, style: DesignType.elms(16, DesignInk.subtitle, FontWeight.w400)),
            ),
          ),
        ],
      );

  /// Rows are built lazily, so each one draws its own part of its month's card.
  Widget _list(List<T> items, double hPad) {
    bool sameMonth(int a, int b) {
      if (b < 0 || b >= items.length) return false;
      final x = widget.dateOf(items[a]), y = widget.dateOf(items[b]);
      return x.year == y.year && x.month == y.month;
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(hPad, AppSpacing.md, hPad, AppSpacing.lg),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final date = widget.dateOf(items[i]);
        final first = !sameMonth(i, i - 1);
        const corner = Radius.circular(AppRadius.md);
        final row = Material(
          color: DesignLook.fill,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.vertical(
            top: first ? corner : Radius.zero,
            bottom: sameMonth(i, i + 1) ? Radius.zero : corner,
          ),
          child: Column(
            children: [
              if (!first) Divider(height: 1, indent: 16, endIndent: 16, color: DesignLook.hairline),
              widget.rowBuilder(items[i], DateFormat('d MMM').format(date)),
            ],
          ),
        );
        if (!first) return row;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpacing.lg, bottom: AppSpacing.xs),
              child: Text(
                DateFormat('MMMM yyyy').format(date),
                style: DesignType.elms(16, DesignInk.primary, FontWeight.w500),
              ),
            ),
            row,
          ],
        );
      },
    );
  }
}

/// A status in plain coloured words.
class DocStatus extends StatelessWidget {
  const DocStatus(this.status, {super.key});
  final (String, Color) status;

  @override
  Widget build(BuildContext context) => Text(
        status.$1,
        textAlign: TextAlign.right,
        style: DesignType.elms(14, status.$2, FontWeight.w500).copyWith(fontFeatures: tabularFigures),
      );
}

/// A note above a document: its state in colour, the reason, and what can be done.
class DocNote extends StatelessWidget {
  const DocNote({super.key, required this.status, required this.color, required this.text, this.actions = const []});
  final String status;
  final Color color;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: DesignCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(status, style: DesignType.elms(16, color, FontWeight.w500)),
              if (text.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(text, style: DesignType.elms(15, DesignInk.primary, FontWeight.w400).copyWith(height: 1.35)),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.xs, children: actions),
              ],
            ],
          ),
        ),
      );
}

/// One document: the client, its number and date, what it is about, and
/// where it stands. Sits on a card.
class DocRow extends StatelessWidget {
  const DocRow({
    super.key,
    required this.client,
    required this.line,
    required this.about,
    required this.statuses,
    required this.onTap,
    this.amount,
    this.isVoid = false,
  });

  final String client;

  /// "INV0048 · 21 Dec"
  final String line;
  final String about;
  final String? amount;
  final List<(String, Color)> statuses;
  final bool isVoid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= AppConstants.tabletBreakpoint;
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400);
    final strike = isVoid ? TextDecoration.lineThrough : null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    client,
                    style: DesignType.elms(16, DesignInk.primary, FontWeight.w500).copyWith(decoration: strike),
                    maxLines: wide ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(line, style: small),
                  if (!wide && about.isNotEmpty) Text(about, style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            if (wide) ...[
              Expanded(
                child: Text(
                  about,
                  style: DesignType.elms(15, DesignInk.primary, FontWeight.w400),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
            ],
            ConstrainedBox(
              // One width on desktop, so the middle column lines up.
              constraints: BoxConstraints(minWidth: wide ? 180 : 0, maxWidth: wide ? 220 : 160),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 4,
                children: [
                  if (amount != null)
                    Text(
                      amount!,
                      style: DesignType.elms(16, isVoid ? DesignInk.subtitle : DesignInk.primary, FontWeight.w600)
                          .copyWith(fontFeatures: tabularFigures, decoration: strike),
                    ),
                  for (final s in statuses) DocStatus(s),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
