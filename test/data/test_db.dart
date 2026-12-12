import 'package:airchat/data/db/app_database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// A fresh in-memory database for one test.
AppDatabase openTestDatabase() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}

MessagesCompanion textMessage(
  String peerId,
  String id, {
  required DateTime at,
  bool outgoing = false,
  bool isRead = false,
  String body = 'hi',
}) => MessagesCompanion.insert(
  peerId: peerId,
  id: id,
  outgoing: outgoing,
  kind: MessageKind.text,
  body: Value(body),
  createdAt: at,
  delivery: outgoing ? DeliveryStatus.sent : DeliveryStatus.received,
  isRead: Value(isRead),
);
