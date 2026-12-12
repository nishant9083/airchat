// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'chat_message.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class ChatMessageAdapter extends TypeAdapter<ChatMessage> {
  @override
  final typeId = 1;

  @override
  ChatMessage read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    dynamic field0,
        field1,
        field2,
        field3,
        field4,
        field5,
        field6,
        field7,
        field8,
        field9,
        field10,
        field11,
        field12;
    for (var i = 0; i < numOfFields; i++) {
      switch (reader.readByte()) {
        case 0:
          field0 = reader.read();
        case 1:
          field1 = reader.read();
        case 2:
          field2 = reader.read();
        case 3:
          field3 = reader.read();
        case 4:
          field4 = reader.read();
        case 5:
          field5 = reader.read();
        case 6:
          field6 = reader.read();
        case 7:
          field7 = reader.read();
        case 8:
          field8 = reader.read();
        case 9:
          field9 = reader.read();
        case 10:
          field10 = reader.read();
        case 11:
          field11 = reader.read();
        case 12:
          field12 = reader.read();
        default:
          reader.read();
      }
    }
    return ChatMessage(
      id: field9 as String,
      senderId: field0 as String,
      text: field1 as String,
      timestamp: field2 as DateTime,
      isMe: field3 as bool,
      isRead: field4 == null ? false : field4 as bool,
      type: field5 == null ? 'text' : field5 as String,
      fileName: field6 as String?,
      filePath: field7 as String?,
      mimeType: field8 as String?,
      transferProgress: (field10 as num?)?.toDouble(),
      status: (field11 as num?)?.toInt(),
      duration: field12 as String?,
    );
  }

  @override
  void write(BinaryWriter writer, ChatMessage obj) {
    writer
      ..writeByte(13)
      ..writeByte(0)
      ..write(obj.senderId)
      ..writeByte(1)
      ..write(obj.text)
      ..writeByte(2)
      ..write(obj.timestamp)
      ..writeByte(3)
      ..write(obj.isMe)
      ..writeByte(4)
      ..write(obj.isRead)
      ..writeByte(5)
      ..write(obj.type)
      ..writeByte(6)
      ..write(obj.fileName)
      ..writeByte(7)
      ..write(obj.filePath)
      ..writeByte(8)
      ..write(obj.mimeType)
      ..writeByte(9)
      ..write(obj.id)
      ..writeByte(10)
      ..write(obj.transferProgress)
      ..writeByte(11)
      ..write(obj.status)
      ..writeByte(12)
      ..write(obj.duration);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChatMessageAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
