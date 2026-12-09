import 'dart:convert';
import 'dart:typed_data';

import 'file_export_io.dart'
    if (dart.library.js_interop) 'file_export_web.dart'
    as impl;

/// Salva um texto como arquivo: no navegador, baixa; no celular, abre o
/// compartilhamento para guardar nos arquivos, mandar por e-mail etc.
/// Devolve `false` se não foi possível.
Future<bool> saveTextFile(String fileName, String text) => impl.saveBytes(
  fileName,
  Uint8List.fromList(utf8.encode(text)),
  'application/json',
);
