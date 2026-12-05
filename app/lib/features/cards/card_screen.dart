import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/file_actions.dart';
import '../../core/vcard.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'business_card_view.dart';

/// View a business card: big QR for in-person sharing, share as image or
/// contact file.
class CardScreen extends ConsumerStatefulWidget {
  const CardScreen({super.key, required this.cardId});
  final String cardId;

  @override
  ConsumerState<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends ConsumerState<CardScreen> {
  final _cardKey = GlobalKey();
  String? _busy; // 'image' | 'vcf'


  Rect? _origin(BuildContext ctx) {
    final box = ctx.findRenderObject() as RenderBox?;
    return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  String _fileBase(BusinessCard c) => c.fullName.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');

  Future<void> _shareImage(BusinessCard c, Rect? origin) async {
    setState(() => _busy = 'image');
    try {
      final boundary = _cardKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = data!.buffer.asUint8List();
      await shareFile(bytes, '${_fileBase(c)}_card.png', 'image/png', origin: origin);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _shareContact(BusinessCard c, Rect? origin) async {
    setState(() => _busy = 'vcf');
    try {
      final bytes = Uint8List.fromList(utf8.encode(buildVCard(c)));
      await shareFile(bytes, '${_fileBase(c)}.vcf', 'text/vcard', origin: origin);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _delete(BusinessCard c) async {
    if (!await confirm(context, title: 'Delete this card?', message: 'Passes already added to a wallet stay there until removed.')) {
      return;
    }
    try {
      await ref.read(cardsRepoProvider).delete(c);
      refreshAll(ref);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _showQr(BusinessCard c) => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(c.fullName, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 4),
              const Text('Scan with a phone camera to save the contact'),
              const SizedBox(height: 16),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(data: buildVCard(c), size: 260, padding: EdgeInsets.zero),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final card = ref.watch(cardProvider(widget.cardId));
    return Scaffold(
      appBar: AppBar(
        title: Text(card.valueOrNull?.label ?? 'Business card'),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/cards/${widget.cardId}/edit'),
          ),
          if (card.hasValue)
            IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(card.value!)),
        ],
      ),
      body: AsyncView<BusinessCard>(
        value: card,
        onRetry: () => ref.invalidate(cardProvider(widget.cardId)),
        builder: (c) => PageBody(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
          children: [
            LayoutBuilder(builder: (context, box) {
              final preview = RepaintBoundary(key: _cardKey, child: BusinessCardView(card: c));
              final actions = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: Builder(
                      builder: (b) => OutlinedButton.icon(
                        onPressed: _busy == null ? () => _shareImage(c, _origin(b)) : null,
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('Share image'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Builder(
                      builder: (b) => OutlinedButton.icon(
                        onPressed: _busy == null ? () => _shareContact(c, _origin(b)) : null,
                        icon: const Icon(Icons.contact_page_outlined),
                        label: const Text('Share contact'),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _showQr(c),
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('Show QR full screen'),
                ),
                const SizedBox(height: 16),
                Text(
                  'Anyone can scan the QR code with their phone camera to save you as a contact. '
                  'Apple Wallet and Google Wallet passes come with the online version of RecKip Vault.',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                ),
              ]);
              if (box.maxWidth < 860) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [preview, const SizedBox(height: 20), actions]);
              }
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 500, child: preview),
                const SizedBox(width: 32),
                Expanded(child: actions),
              ]);
            }),
          ],
        ),
      ),
    );
  }
}

