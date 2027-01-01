import 'package:flutter/services.dart';

import 'emoji.dart';
import 'model.dart';
import 'remote.dart';
import 'store.dart';
import 'text.dart';
import 'theme.dart';
import 'ui.dart';

const apkLink = 'https://github.com/MarcKunst/Check/releases/latest/download/check.apk';

/// De knop met een emoji erop.
class EmojiButton extends StatelessWidget {
  const EmojiButton({super.key, required this.emoji, required this.onTap, this.label = 'Andere emoji'});
  final String emoji, label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: Theme.of(context).colorScheme.outlineVariant,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox.square(
              dimension: 56,
              child: Center(
                child: Text(emoji,
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(fontSize: 30, height: 1.2)),
              ),
            ),
          ),
        ),
      );
}

// Product wijzigen

Future<void> editItem(BuildContext context, Item item) {
  final store = StoreScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  return showPanel<void>(context, (_) => _ItemPanel(store: store, item: item, messenger: messenger));
}

class _ItemPanel extends StatefulWidget {
  const _ItemPanel({required this.store, required this.item, required this.messenger});
  final Store store;
  final Item item;
  final ScaffoldMessengerState messenger;

  @override
  State<_ItemPanel> createState() => _ItemPanelState();
}

class _ItemPanelState extends State<_ItemPanel> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _qty = TextEditingController(text: widget.item.qty);
  late String _emoji = widget.item.emoji;
  late String _shop = widget.item.shop;

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    super.dispose();
  }

  void _save() {
    final name = capital(_name.text.trim());
    if (name.isEmpty) return;
    widget.store.edit(widget.item,
        name: name, qty: _qty.text.trim(), emoji: _emoji, shop: _shop);
    Navigator.pop(context);
  }

  void _remove() {
    widget.store.remove(widget.item);
    Navigator.pop(context);
    widget.messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${widget.item.name} verwijderd'),
        action: SnackBarAction(
            label: 'Terugzetten', onPressed: () => widget.store.restore(widget.item)),
      ));
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            EmojiButton(
              emoji: widget.store.draw(_emoji),
              onTap: () async {
                final picked = await pickEmoji(context, widget.store);
                if (picked != null && mounted) setState(() => _emoji = picked);
              },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _name,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Product', counterText: ''),
                onSubmitted: (_) => _save(),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: _qty,
            maxLength: 60,
            decoration: const InputDecoration(
                labelText: 'Hoeveel', hintText: 'Bijvoorbeeld 2 pakken', counterText: ''),
            onSubmitted: (_) => _save(),
          ),
          if (widget.store.shops.length > 1) ...[
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in widget.store.shops)
                ChoiceChip(
                  label: Text(s.name),
                  selected: s.id == _shop,
                  showCheckmark: false,
                  selectedColor: shopColor(s.color),
                  backgroundColor: Theme.of(context).colorScheme.outlineVariant,
                  side: BorderSide.none,
                  labelStyle: TextStyle(
                    fontFamily: 'Instrument',
                    fontWeight: FontWeight.w600,
                    color: s.id == _shop
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurface,
                  ),
                  onSelected: (_) => setState(() => _shop = s.id),
                ),
            ]),
          ],
          const SizedBox(height: 20),
          Row(children: [
            TextButton(onPressed: _remove, child: const Text('Verwijderen')),
            const SizedBox(width: 12),
            Expanded(child: FilledButton(onPressed: _save, child: const Text('Opslaan'))),
          ]),
        ],
      );
}

// Winkel maken of wijzigen

Future<void> editShop(BuildContext context, [Shop? shop]) {
  final store = StoreScope.read(context);
  return showPanel<void>(context, (_) => _ShopPanel(store: store, shop: shop));
}

class _ShopPanel extends StatefulWidget {
  const _ShopPanel({required this.store, this.shop});
  final Store store;
  final Shop? shop;

  @override
  State<_ShopPanel> createState() => _ShopPanelState();
}

class _ShopPanelState extends State<_ShopPanel> {
  late final _name = TextEditingController(text: widget.shop?.name ?? '');
  late int _color = widget.shop?.color ?? widget.store.shops.length % shopColors.length;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = capital(_name.text.trim());
    if (name.isEmpty) return;
    widget.store.putShop(old: widget.shop, name: name, color: _color);
    Navigator.pop(context);
  }

  Future<void> _remove() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${widget.shop!.name} verwijderen?'),
        content: const Text('De hele lijst van deze winkel verdwijnt op allebei de telefoons. '
            'Je kunt dit niet terugdraaien.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false), child: const Text('Annuleren')),
          TextButton(
              onPressed: () => Navigator.pop(context, true), child: const Text('Verwijderen')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    widget.store.removeShop(widget.shop!);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.shop == null ? 'Winkel toevoegen' : 'Winkel wijzigen',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            autofocus: widget.shop == null,
            maxLength: 30,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Naam', counterText: ''),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 4, children: [
            for (final (i, color) in shopColors.indexed)
              Semantics(
                button: true,
                selected: i == _color,
                label: 'Kleur ${shopColorNames[i]}',
                excludeSemantics: true,
                onTap: () => setState(() => _color = i),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => _color = i),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: CircleAvatar(
                      radius: 19,
                      backgroundColor: color,
                      child: i == _color
                          ? const Icon(Icons.check_rounded, color: Colors.white)
                          : null,
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 20),
          Row(children: [
            if (widget.shop != null) ...[
              TextButton(onPressed: _remove, child: const Text('Verwijderen')),
              const SizedBox(width: 12),
            ],
            Expanded(child: FilledButton(onPressed: _save, child: const Text('Opslaan'))),
          ]),
        ],
      );
}

// Samen delen

Future<void> showInvite(BuildContext context) {
  final store = StoreScope.read(context);
  final code = prettyCode(store.home!);
  final text = Theme.of(context).textTheme;
  return showPanel<void>(
    context,
    (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Samen delen', style: text.titleLarge),
        const SizedBox(height: 8),
        Text(
          'Installeer Check op de andere telefoon en vul daar deze code in. Daarna zien jullie '
          'dezelfde lijstjes.',
          style: text.bodyMedium,
        ),
        const SizedBox(height: 16),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: SelectableText(code, style: text.headlineLarge?.copyWith(letterSpacing: 1)),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => store.share(
              'Doe mee met onze boodschappenlijstjes in Check.\n\n'
              '1. Installeer de app: $apkLink\n'
              '2. Kies "Ik heb een code gekregen" en vul in: $code'),
          child: const Text('Uitnodiging sturen'),
        ),
        const SizedBox(height: 12),
        Text(
          'Wie de code heeft, kan meekijken en meedoen. Bewaar hem ook zelf, want op een nieuwe '
          'telefoon haal je hiermee je lijstjes terug.',
          style: text.bodySmall,
        ),
      ],
    ),
  );
}
