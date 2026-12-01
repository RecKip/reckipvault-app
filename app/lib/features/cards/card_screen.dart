import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/vcard.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import 'business_card_view.dart';

/// View a business card: big QR for in-person sharing, share as image or
/// contact file, and add to Apple Wallet / Google Wallet.
class CardScreen extends ConsumerStatefulWidget {
  const CardScreen({super.key, required this.cardId});
  final String cardId;

  @override
  ConsumerState<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends ConsumerState<CardScreen> {
  final _cardKey = GlobalKey();
  String? _busy; // 'apple' | 'google' | 'image' | 'vcf'

  bool get _showApple =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS;
  bool get _showGoogle => kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  Rect? _origin(BuildContext ctx) {
    final box = ctx.findRenderObject() as RenderBox?;
    return box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  String _fileBase(BusinessCard c) => c.fullName.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');

  Future<void> _wallet(BusinessCard c, String platform) async {
    setState(() => _busy = platform);
    try {
      final url = await ref.read(cardsRepoProvider).walletUrl(c.id, platform);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _shareImage(BusinessCard c, Rect? origin) async {
    setState(() => _busy = 'image');
    try {
      final boundary = _cardKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = data!.buffer.asUint8List();
      await Share.shareXFiles(
        [XFile.fromData(bytes, mimeType: 'image/png', name: '${_fileBase(c)}_card.png')],
        subject: '${c.fullName} — business card',
        sharePositionOrigin: origin,
      );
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
      await Share.shareXFiles(
        [XFile.fromData(bytes, mimeType: 'text/vcard', name: '${_fileBase(c)}.vcf')],
        subject: c.fullName,
        sharePositionOrigin: origin,
      );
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
        builder: (c) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                RepaintBoundary(key: _cardKey, child: BusinessCardView(card: c)),
                const SizedBox(height: 20),
                if (_showApple)
                  _WalletButton(
                    label: 'Add to Apple Wallet',
                    icon: Icons.wallet,
                    dark: true,
                    busy: _busy == 'apple',
                    onPressed: _busy == null ? () => _wallet(c, 'apple') : null,
                  ),
                if (_showApple && _showGoogle) const SizedBox(height: 10),
                if (_showGoogle)
                  _WalletButton(
                    label: 'Add to Google Wallet',
                    icon: Icons.account_balance_wallet_outlined,
                    dark: true,
                    busy: _busy == 'google',
                    onPressed: _busy == null ? () => _wallet(c, 'google') : null,
                  ),
                const SizedBox(height: 20),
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
                  'The wallet pass shows your details and the same QR code. Edit the card and add it again to update it.',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WalletButton extends StatelessWidget {
  const _WalletButton({required this.label, required this.icon, required this.dark, required this.busy, this.onPressed});
  final String label;
  final IconData icon;
  final bool dark;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 50,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: onPressed,
          icon: busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Icon(icon),
          label: Text(label, style: const TextStyle(fontSize: 16)),
        ),
      );
}
