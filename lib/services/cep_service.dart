import 'dart:convert';

import 'package:http/http.dart' as http;

class CepAddress {
  const CepAddress({required this.street, required this.neighborhood});

  final String street;
  final String neighborhood;
}

/// Consulta de CEP pelo ViaCEP para preencher rua e bairro.
class CepService {
  static Future<CepAddress?> lookup(String rawCep) async {
    final clean = rawCep.replaceAll(RegExp(r'\D'), '');
    if (clean.length != 8) return null;
    try {
      final res = await http
          .get(Uri.parse('https://viacep.com.br/ws/$clean/json/'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final data =
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      if (data['erro'] != null) return null;
      return CepAddress(
        street: data['logradouro'] as String? ?? '',
        neighborhood: data['bairro'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}
