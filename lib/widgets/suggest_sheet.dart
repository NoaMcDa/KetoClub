// SDK Material until the material_ui move; see analysis_options.yaml.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:ketoclub/l10n/generated/app_localizations.dart';
import 'package:ketoclub/models/menu.dart';
import 'package:ketoclub/models/suggestion.dart';
import 'package:ketoclub/services/community/suggestion_client.dart';
import 'package:ketoclub/utils/dish_kind.dart';
import 'package:ketoclub/widgets/app_notice.dart';
import 'package:ketoclub/widgets/app_sheet.dart';
import 'package:ketoclub/widgets/suggestion_copy.dart';

/// The suggest sheet's Send button.
const Key suggestSendKey = ValueKey<String>('suggest-send');

/// The suggest sheet's dish picker (a waiter line).
const Key suggestDishKey = ValueKey<String>('suggest-dish');

/// The suggest sheet's main text: the waiter line, or the note of an
/// out-of-date menu or a new restaurant.
const Key suggestTextKey = ValueKey<String>('suggest-text');

/// The suggest sheet's name field (a correction or a new restaurant).
const Key suggestNameKey = ValueKey<String>('suggest-name');

/// The suggest sheet's address field.
const Key suggestAddressKey = ValueKey<String>('suggest-address');

/// The suggest sheet's city field.
const Key suggestCityKey = ValueKey<String>('suggest-city');

/// The suggest sheet's link field (a new restaurant).
const Key suggestLinkKey = ValueKey<String>('suggest-link');

/// The key of the choice of [kind] on the suggest sheet.
Key suggestKindKey(SuggestionKind kind) =>
    ValueKey<String>('suggest-kind-${kind.name}');

/// The restaurant a suggestion is about, as the sheet shows it: its
/// current name and place (prefilled in a correction) and its [menu] (the
/// dishes a waiter line can be for), or null when it is not read.
@immutable
final class SuggestionSubject {
  /// The restaurant called [name], at [address] in [city].
  const new({this.name, this.address, this.city, this.menu});

  /// Its current name, or null.
  final String? name;

  /// Its current address, or null.
  final String? address;

  /// Its current city, or null.
  final String? city;

  /// Its stored menu, or null.
  final Menu? menu;
}

/// Opens [SuggestSheet] offering [kinds] (the first chosen) about
/// [subject]; true once a suggestion was received. The caller has made
/// sure someone is signed in.
Future<bool> showSuggestSheet(
  BuildContext context, {
  required List<SuggestionKind> kinds,
  required Future<SuggestionResult<MySuggestion>> Function(
    SuggestionKind kind,
    Map<String, Object?> content,
  )
  send,
  SuggestionSubject subject = const SuggestionSubject(),
}) async {
  final sent = await showKetoClubSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (_) => SuggestSheet(kinds: kinds, subject: subject, send: send),
  );
  return sent ?? false;
}

/// Suggest a change (issue #662): a better waiter line for one dish, an
/// out-of-date menu, a wrong name or place, or a restaurant to add. Says
/// that the owner reviews it first, sends it once, and closes with true
/// when it is received; a failure stays on the sheet in its own words.
class SuggestSheet extends StatefulWidget {
  /// The sheet offering [kinds] about [subject], sending through [send].
  const new({
    required this.kinds,
    required this.send,
    this.subject = const SuggestionSubject(),
    super.key,
  }) : assert(kinds.length > 0, 'offer at least one kind');

  /// What can be suggested here, the first chosen.
  final List<SuggestionKind> kinds;

  /// The restaurant it is about.
  final SuggestionSubject subject;

  /// Sends the suggestion: one request.
  final Future<SuggestionResult<MySuggestion>> Function(
    SuggestionKind kind,
    Map<String, Object?> content,
  )
  send;

  @override
  State<SuggestSheet> createState() => _SuggestSheetState();
}

class _SuggestSheetState extends State<SuggestSheet> {
  late SuggestionKind _kind = widget.kinds.first;
  String? _dishId;
  final TextEditingController _text = TextEditingController();
  late final TextEditingController _name = TextEditingController(
    text: _correcting ? widget.subject.name ?? '' : '',
  );
  late final TextEditingController _address = TextEditingController(
    text: _correcting ? widget.subject.address ?? '' : '',
  );
  late final TextEditingController _city = TextEditingController(
    text: _correcting ? widget.subject.city ?? '' : '',
  );
  final TextEditingController _link = TextEditingController();
  bool _sending = false;
  String? _error;

  bool get _correcting => widget.kinds.contains(SuggestionKind.placeCorrection);

  @override
  void dispose() {
    for (final field in [_text, _name, _address, _city, _link]) {
      field.dispose();
    }
    super.dispose();
  }

  /// The menu's food, by id: what a waiter line can be for.
  late final Map<String, Dish> _dishes = <String, Dish>{
    for (final category in widget.subject.menu?.categories ?? <MenuCategory>[])
      for (final dish in category.dishes)
        if (dishKindOf(category: category.name, dish: dish) == DishKind.food)
          dish.id: dish,
  };

  /// What the sheet sends for [_kind], or null with [_error] set when the
  /// form cannot be sent as it is. Mirrors the backend's rules, which
  /// decide.
  Map<String, Object?>? _content(AppLocalizations l10n) {
    String trimmed(TextEditingController field) => field.text.trim();
    switch (_kind) {
      case SuggestionKind.waiterLine:
        final dish = _dishes[_dishId];
        final text = trimmed(_text);
        if (dish == null) {
          _error = l10n.suggestProblemDishRequired;
          return null;
        }
        if (text.length < suggestionTextMinLength) {
          _error = l10n.suggestProblemTextTooShort;
          return null;
        }
        return <String, Object?>{
          'dish_id': dish.id,
          'dish_name': dish.name,
          'text': text,
        };
      case SuggestionKind.outdatedMenu:
        return <String, Object?>{'note': trimmed(_text)};
      case SuggestionKind.placeCorrection:
        final subject = widget.subject;
        final changed = <String, Object?>{
          if (trimmed(_name).isNotEmpty && trimmed(_name) != subject.name)
            'name': trimmed(_name),
          if (trimmed(_address).isNotEmpty &&
              trimmed(_address) != subject.address)
            'address': trimmed(_address),
          if (trimmed(_city).isNotEmpty && trimmed(_city) != subject.city)
            'city': trimmed(_city),
        };
        if (changed.isEmpty) {
          _error = l10n.suggestProblemNothingToChange;
          return null;
        }
        return changed;
      case SuggestionKind.newRestaurant:
        if (trimmed(_name).isEmpty) {
          _error = l10n.suggestProblemNameRequired;
          return null;
        }
        final link = trimmed(_link);
        if (link.isNotEmpty && !link.toLowerCase().startsWith('https://')) {
          _error = l10n.suggestProblemLinkInvalid;
          return null;
        }
        return <String, Object?>{
          'name': trimmed(_name),
          'address': trimmed(_address),
          'city': trimmed(_city),
          'link': link,
          'note': trimmed(_text),
        };
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _error = null);
    final content = _content(l10n);
    if (content == null) {
      setState(() {});
      return;
    }
    setState(() => _sending = true);
    final result = await widget.send(_kind, content);
    if (!mounted) return;
    switch (result) {
      case SuggestionDone():
        Navigator.of(context).pop(true);
      case SuggestionFailed(:final reason, :final problem):
        setState(() {
          _sending = false;
          _error = suggestionFailureCopy(l10n, reason, problem: problem);
        });
    }
  }

  Widget _field(
    Key key,
    TextEditingController controller,
    String label, {
    int maxLength = suggestionNameMaxLength,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextField(
        key: key,
        controller: controller,
        enabled: !_sending,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: 1,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  List<Widget> _form(AppLocalizations l10n) {
    switch (_kind) {
      case SuggestionKind.waiterLine:
        if (_dishes.isEmpty) {
          return [
            const SizedBox(height: 8),
            AppNotice.info(message: l10n.suggestNoDishes),
          ];
        }
        return [
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: suggestDishKey,
            initialValue: _dishId,
            isExpanded: true,
            decoration: InputDecoration(labelText: l10n.suggestDishLabel),
            items: [
              for (final dish in _dishes.values)
                DropdownMenuItem<String>(
                  value: dish.id,
                  child: Text(dish.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _sending ? null : (id) => setState(() => _dishId = id),
          ),
          _field(
            suggestTextKey,
            _text,
            l10n.suggestWaiterLineLabel,
            maxLength: suggestionTextMaxLength,
            maxLines: 4,
          ),
        ];
      case SuggestionKind.outdatedMenu:
        return [
          _field(
            suggestTextKey,
            _text,
            l10n.suggestNoteLabel,
            maxLength: suggestionTextMaxLength,
            maxLines: 3,
          ),
        ];
      case SuggestionKind.placeCorrection:
        return [
          _field(suggestNameKey, _name, l10n.suggestNameLabel),
          _field(suggestAddressKey, _address, l10n.suggestAddressLabel),
          _field(
            suggestCityKey,
            _city,
            l10n.suggestCityLabel,
            maxLength: suggestionCityMaxLength,
          ),
        ];
      case SuggestionKind.newRestaurant:
        return [
          _field(suggestNameKey, _name, l10n.suggestNameLabel),
          _field(suggestAddressKey, _address, l10n.suggestAddressLabel),
          _field(
            suggestCityKey,
            _city,
            l10n.suggestCityLabel,
            maxLength: suggestionCityMaxLength,
          ),
          _field(
            suggestLinkKey,
            _link,
            l10n.suggestLinkLabel,
            maxLength: 500,
            keyboardType: TextInputType.url,
          ),
          _field(
            suggestTextKey,
            _text,
            l10n.suggestNoteLabel,
            maxLength: suggestionTextMaxLength,
            maxLines: 3,
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final error = _error;
    final canSend =
        !_sending && !(_kind == SuggestionKind.waiterLine && _dishes.isEmpty);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                widget.kinds.length == 1
                    ? suggestionKindLabel(l10n, _kind)
                    : l10n.suggestSheetTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 8),
            Text(l10n.suggestSheetIntro, style: theme.textTheme.bodyMedium),
            if (widget.kinds.length > 1) ...[
              const SizedBox(height: 8),
              RadioGroup<SuggestionKind>(
                groupValue: _kind,
                onChanged: (value) {
                  if (_sending || value == null) return;
                  setState(() {
                    _kind = value;
                    _error = null;
                  });
                },
                child: Column(
                  children: [
                    for (final kind in widget.kinds)
                      RadioListTile<SuggestionKind>(
                        key: suggestKindKey(kind),
                        value: kind,
                        contentPadding: EdgeInsets.zero,
                        title: Text(suggestionKindLabel(l10n, kind)),
                      ),
                  ],
                ),
              ),
            ],
            ..._form(l10n),
            if (error != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: AppNotice.info(
                  icon: Icons.error_outline,
                  message: error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: suggestSendKey,
              onPressed: canSend ? _send : null,
              child: Text(l10n.suggestSend),
            ),
          ],
        ),
      ),
    );
  }
}
