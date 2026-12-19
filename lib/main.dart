import 'package:airchat/app/app.dart';
import 'package:airchat/app/bootstrap.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main([List<String> args = const []]) async {
  final container = await bootstrap(args);
  runApp(
    UncontrolledProviderScope(container: container, child: const AirChatRoot()),
  );
}
