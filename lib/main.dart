import 'package:airchat/app/app.dart';
import 'package:airchat/app/bootstrap.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  await bootstrap();
  runApp(const AirChatRoot());
}
