import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../gif_config.dart';
import '../models.dart';
import '../stickers.dart';
import '../theme.dart';
import 'pidgin_sticker.dart';

/// Lets you pick a sticker or a GIF. Returns null if you close it.
Future<Draft?> showStickerSheet(BuildContext context) {
  return showModalBottomSheet<Draft>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.of(context).background,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const _StickerSheet(),
  );
}

class StickerImage extends StatelessWidget {
  const StickerImage(this.id, {super.key, this.size});

  final String id;
  final double? size;

  @override
  Widget build(BuildContext context) {
    if (pidginStickers.containsKey(id)) return PidginSticker(id, size: size);
    final words = stickers[id];
    // An old copy of Ping may not have a newer sticker.
    if (words == null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text('Refresh Ping to see this sticker',
            style: TextStyle(color: AppColors.of(context).secondary)),
      );
    }
    return Image.asset('assets/stickers/$id.png',
        width: size, height: size, semanticLabel: 'Sticker: $words');
  }
}

class _StickerSheet extends StatefulWidget {
  const _StickerSheet();

  @override
  State<_StickerSheet> createState() => _StickerSheetState();
}

class _StickerSheetState extends State<_StickerSheet> {
  bool _gifs = false;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.55;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            const SizedBox(height: 14),
            if (giphyKey.isEmpty)
              Text('Stickers',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: AppColors.of(context).text))
            else
              CupertinoSlidingSegmentedControl<bool>(
                groupValue: _gifs,
                children: const {
                  false: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 26),
                      child: Text('Stickers')),
                  true: Text('GIFs'),
                },
                onValueChanged: (value) =>
                    setState(() => _gifs = value ?? false),
              ),
            const SizedBox(height: 10),
            Expanded(child: _gifs ? const GifSearch() : _stickers()),
          ],
        ),
      ),
    );
  }

  Widget _stickers() => GridView.extent(
        maxCrossAxisExtent: 124,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        children: [
          for (final id in [...stickers.keys, ...pidginStickers.keys])
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.pop(context, Draft(sticker: id)),
              child: Padding(
                  padding: const EdgeInsets.all(4), child: StickerImage(id)),
            ),
        ],
      );
}

class GifSearch extends StatefulWidget {
  const GifSearch({super.key});

  @override
  State<GifSearch> createState() => _GifSearchState();
}

class _GifSearchState extends State<GifSearch> {
  List<Gif>? _results;
  bool _failed = false;
  Timer? _wait;
  int _search = 0;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _typed(String text) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 500), () => _load(text.trim()));
  }

  Future<void> _load(String words) async {
    final search = ++_search;
    setState(() => _failed = false);
    List<Gif>? found;
    try {
      final response = await http.get(Uri.https(
        'api.giphy.com',
        words.isEmpty ? '/v1/gifs/trending' : '/v1/gifs/search',
        {
          'api_key': giphyKey,
          'limit': '24',
          'rating': 'pg',
          if (words.isNotEmpty) 'q': words,
        },
      ));
      if (response.statusCode == 200) found = gifsFrom(response.body);
    } catch (_) {}
    if (!mounted || search != _search) return;
    setState(() {
      _results = found ?? _results;
      _failed = found == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final results = _results;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: CupertinoSearchTextField(
            placeholder: 'Search GIPHY',
            onChanged: _typed,
            backgroundColor: colors.field,
            style: TextStyle(
                color: colors.text, fontSize: 17, fontFamily: appFont),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _failed
              ? Center(
                  child: Text('Could not load GIFs. Try again in a moment.',
                      style: TextStyle(color: colors.secondary)))
              : results == null
                  ? const Center(child: CupertinoActivityIndicator())
                  : results.isEmpty
                      ? Center(
                          child: Text('No GIFs found.',
                              style: TextStyle(color: colors.secondary)))
                      : GridView.extent(
                          maxCrossAxisExtent: 190,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          childAspectRatio: 1.25,
                          children: [
                            for (final gif in results)
                              GestureDetector(
                                onTap: () =>
                                    Navigator.pop(context, Draft(gif: gif)),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: ColoredBox(
                                    color: colors.field,
                                    child: Image.network(gif.url,
                                        fit: BoxFit.cover,
                                        semanticLabel: 'GIF'),
                                  ),
                                ),
                              ),
                          ],
                        ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text('Powered by GIPHY',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.secondary)),
        ),
      ],
    );
  }
}

/// Reads GIPHY's answer. The 200-pixel copies keep mobile data use low.
List<Gif> gifsFrom(String body) {
  final data = (jsonDecode(body) as Map)['data'] as List;
  final gifs = <Gif>[];
  for (final item in data) {
    final small = ((item as Map)['images'] as Map?)?['fixed_width'];
    if (small is! Map || small['url'] is! String) continue;
    double size(String key) =>
        double.tryParse('${small[key]}') ?? 200; // GIPHY sends text.
    gifs.add(Gif(
        url: small['url'] as String,
        width: size('width'),
        height: size('height')));
  }
  return gifs;
}
