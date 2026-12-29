import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_button.dart';
import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';
import '../../services/seerr/seerr_exceptions.dart';
import '../../utils/app_logger.dart';
import '../../utils/catalog_navigation_helper.dart';
import '../../utils/snackbar_helper.dart';
import '../../watchlist/request_desk.dart';
import '../../watchlist/watchlist_entry.dart';
import '../../widgets/seerr_request_sheet.dart';
import 'add_titles_screen.dart';

/// Connects to the server's request page, with the account's password where
/// that does not work without. False when the person turned it down.
Future<bool> connectRequests(BuildContext context) async {
  if (await context.read<RequestDesk>().connect()) return true;
  if (!context.mounted) return false;
  final desk = context.read<RequestDesk>();
  return await showDialog<bool>(
        context: context,
        builder: (_) => _ConnectRequestsDialog(desk: desk),
      ) ??
      false;
}

/// Asks for [entry] to be put on the server.
Future<void> requestTitle(BuildContext context, WatchlistEntry entry) async {
  final desk = context.read<RequestDesk>();
  if (!await connectRequests(context) || !context.mounted) return;

  final found = await desk.lookUp(entry);
  if (!context.mounted) return;
  final source = desk.source;
  final tmdbId = found?.ids.tmdb ?? entry.ids.tmdb;
  if (source == null) return;
  if (tmdbId == null) {
    // Not recognised by its name: the person picks it from a search.
    await openAddTitles(context, query: entry.title);
    return;
  }
  switch (standingOf(found?.serverState)) {
    case RequestStanding.onServer:
      showAppSnackBar(context, t.watchlist.availableNow);
      return;
    case RequestStanding.requested:
      showAppSnackBar(context, t.watchlist.alreadyRequested);
      return;
    case RequestStanding.open:
      break;
  }
  if (!source.canRequest(entry.kind)) {
    showAppSnackBar(context, t.watchlist.requestNotAllowed);
    return;
  }
  await showSeerrRequestSheet(
    context,
    source: source,
    kind: entry.kind,
    tmdbId: tmdbId,
    title: found?.title ?? entry.title,
  );
  final now = await desk.lookUp(entry, again: true);
  if (standingOf(now?.serverState) == RequestStanding.requested) desk.noteAsked();
}

/// The page about a title that is not on the server.
Future<void> openWantedTitle(BuildContext context, WatchlistEntry entry) async {
  final found = await context.read<RequestDesk>().lookUp(entry);
  if (context.mounted) await navigateToCatalogItem(context, found ?? entry.toCatalogItem());
}

Future<void> openAddTitles(BuildContext context, {String query = ''}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => AddTitlesScreen(query: query)));

class _ConnectRequestsDialog extends StatefulWidget {
  const _ConnectRequestsDialog({required this.desk});

  final RequestDesk desk;

  @override
  State<_ConnectRequestsDialog> createState() => _ConnectRequestsDialogState();
}

class _ConnectRequestsDialogState extends State<_ConnectRequestsDialog> {
  final _password = TextEditingController();
  final _passwordFocus = FocusNode(debugLabel: 'ConnectRequests:Field');
  final _confirmFocus = FocusNode(debugLabel: 'ConnectRequests:Confirm');
  bool _connecting = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _error = null;
    });
    String? error;
    try {
      await widget.desk.connectWithPassword(_password.text);
      if (!widget.desk.isConnected) error = t.watchlist.connectFailed;
    } on SeerrAuthException catch (e) {
      appLogger.w('Requests turned the sign-in down', error: e);
      error = e.statusCode == 401 || e.statusCode == 403 ? t.profiles.wrongPassword : t.watchlist.connectFailed;
    } catch (e, stackTrace) {
      appLogger.w('Requests could not be connected', error: e, stackTrace: stackTrace);
      error = t.watchlist.connectFailed;
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _connecting = false;
      _error = error;
    });
    _password.selection = TextSelection(baseOffset: 0, extentOffset: _password.text.length);
    // The field was disabled meanwhile, which took its focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _passwordFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final cancel = _connecting ? null : () => Navigator.of(context).pop(false);
    final connect = _connecting ? null : _connect;
    return AlertDialog(
      title: Text(t.watchlist.connectTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(t.watchlist.connectMessage(user: widget.desk.userName ?? '')),
            const SizedBox(height: 18),
            FocusableTextField(
              controller: _password,
              focusNode: _passwordFocus,
              autofocus: true,
              obscureText: true,
              enabled: !_connecting,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(hintText: t.profiles.accountPassword, errorText: _error, errorMaxLines: 3),
              onSubmitted: (_) => _connect(),
              onNavigateDown: _confirmFocus.requestFocus,
            ),
          ],
        ),
      ),
      actions: [
        FocusableButton(
          useBackgroundFocus: true,
          onPressed: cancel,
          child: TextButton(onPressed: cancel, child: Text(t.common.cancel)),
        ),
        FocusableButton(
          focusNode: _confirmFocus,
          useBackgroundFocus: true,
          onPressed: connect,
          child: FilledButton(onPressed: connect, child: Text(t.watchlist.connectAction)),
        ),
      ],
    );
  }
}
