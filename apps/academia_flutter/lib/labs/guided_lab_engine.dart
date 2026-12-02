import 'dart:convert';
import 'package:laboratory_core/laboratory_core.dart';
import 'guided_lab_catalog.dart';

/// Calculations for the synthetic workshops. Never access external evidence.
String executeGuidedLab(GuidedLab lab, String input) {
  if (input.trim().isEmpty || input.length > 20000) {
    throw const FormatException('Informe uma entrada não vazia, de até 20.000 caracteres.');
  }
  switch (lab.domain) {
    case LabDomain.telephony:
      final lines = const LineSplitter().convert(input).where((s) => s.trim().isNotEmpty).toList();
      const header = 'call_id,timestamp,caller_msisdn,callee_msisdn,duration_sec,cell_tower_id';
      if (lines.length < 2 || lines.first.trim() != header) {
        throw const FormatException('Use o cabeçalho indicado e pelo menos um registro.');
      }
      final ids = <String>{};
      for (final line in lines.skip(1)) {
        final fields = line.split(',').map((s) => s.trim()).toList();
        if (fields.length != 6 || fields.any((s) => s.isEmpty)) {
          throw const FormatException('Cada registro deve conter seis campos preenchidos.');
        }
        if (!ids.add(fields[0])) {
          return 'ALERTA: chave call_id repetida: '+fields[0]+
              '. Agregação suspensa. Preserve o original e confira a duplicidade.';
        }
        if (!fields[1].endsWith('Z') || DateTime.tryParse(fields[1]) == null ||
            (int.tryParse(fields[4]) ?? -1) < 0) {
          throw const FormatException('Verifique timestamp UTC com Z e duração inteira não negativa.');
        }
      }
      final records = TelephonyExecutor.parseCdrCsv(input);
      final groups = TelephonyExecutor.aggregateErbTowers(records);
      return ['Registros válidos: '+records.length.toString(),
        for (final g in groups.values)
          g.towerId+': '+g.totalHits.toString()+' registro(s); '+g.totalDurationSec.toString()+' s',
        'Limite: estação registrada não equivale à localização exata do usuário.'].join('\n');
    case LabDomain.digitalForensics:
      final pair = input.split('\n');
      if (pair.length != 2 || pair.any((s) => s.isEmpty)) {
        throw const FormatException('Informe dois textos não vazios, um por linha. Espaços são preservados.');
      }
      final a = utf8.encode(pair[0]), b = utf8.encode(pair[1]);
      final h1 = DigitalForensicsExecutor.calculateHashes(a).sha256;
      final h2 = DigitalForensicsExecutor.calculateHashes(b).sha256;
      return 'Referência: '+a.length.toString()+' bytes\nSHA-256: '+h1+
          '\nCópia: '+b.length.toString()+' bytes\nSHA-256: '+h2+
          '\nResumos '+(h1==h2?'iguais.':'diferentes.')+
          '\nEscopo: textos UTF-8, não arquivos reais; a quebra separadora não entra no hash.';
    case LabDomain.mathematics:
      final v = input.split(',').map((s) => double.tryParse(s.trim())).toList();
      if(v.length!=3 || v.any((x)=>x==null || !x.isFinite || x<0 || x>1)) {
        throw const FormatException('Use três probabilidades de 0 a 1, com ponto decimal.');
      }
      final p=v[0]!, s=v[1]!, e=v[2]!;
      final tp=p*s, fp=(1-p)*(1-e);
      if(tp+fp==0) throw const FormatException('P(+) = 0: posterior indefinida.');
      final r=MathematicsExecutor.computeBayesianProbability(prior:p,sensitivity:s,specificity:e);
      return 'Verdadeiros positivos esperados em 10.000: '+(tp*10000).toStringAsFixed(2)+
          '\nFalsos positivos esperados em 10.000: '+(fp*10000).toStringAsFixed(2)+
          '\nP(H|+) = '+(100*r.posterior).toStringAsFixed(2)+'%\nResultado condicionado às premissas.';
    case LabDomain.programming:
      final sql=input.trim();
      // Restrict experimental queries to one small read-only SELECT on the toy table.
      final query=sql.endsWith(';')?sql.substring(0,sql.length-1):sql;
      if (query.length>500 || !RegExp(r'^SELECT\s',caseSensitive:false).hasMatch(query) ||
          !RegExp(r'\bFROM\s+lab_data\b',caseSensitive:false).hasMatch(query) ||
          query.contains(';') || query.contains('--') || query.contains('/*') ||
          RegExp(r'\b(ATTACH|DETACH|PRAGMA|INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|REPLACE|WITH|JOIN|UNION|INTERSECT|EXCEPT|LOAD_EXTENSION|RANDOMBLOB|ZEROBLOB|PRINTF|FORMAT|READFILE|WRITEFILE)\b',caseSensitive:false).hasMatch(query) ||
          RegExp(r'\bSELECT\b',caseSensitive:false).allMatches(query).length!=1) {
        throw const FormatException('Use uma consulta SELECT simples sobre lab_data, sem subconsultas ou comandos de escrita.');
      }
      final r=ProgrammingExecutor.executeSql(setupStatements:[
        'CREATE TABLE lab_data (id INT, val TEXT, status TEXT);',
        "INSERT INTO lab_data VALUES (1,'A','recebido'),(2,'B','recebido'),(3,'C','revisao'),(4,'D',NULL);",
      ],query:query);
      return ['Colunas: '+r.columnNames.join(' | '),
        for(final row in r.rows) row.map((x)=>x?.toString()??'NULL').join(' | '),
        'Linhas retornadas: '+r.rows.length.toString()].join('\n');
    case LabDomain.informatics:
      final mode=input.trim();
      if(!RegExp(r'^[0-7]{3}$').hasMatch(mode)) {
        throw const FormatException('Informe exatamente três dígitos octais de 0 a 7.');
      }
      final r=InformaticsExecutor.parsePermissions(mode);
      return 'Modo '+mode+': '+r.rwxString+
          '\nProprietário: '+r.rwxString.substring(1,4)+
          '\nGrupo: '+r.rwxString.substring(4,7)+
          '\nOutros: '+r.rwxString.substring(7,10)+
          '\nNão é um registro de acessos efetivos.';
    case LabDomain.linguistics:
      const labels={'hedging':'Atenuação','certainty':'Certeza expressa','negation':'Negação','hesitation':'Hesitação'};
      final m=LinguisticsExecutor.analyzeLexicalMarkers(input);
      return ['Marcadores do léxico: '+m.length.toString(),
        for(final x in m) (labels[x.category]??x.category)+': '+x.token,
        'Busca lexical limitada: contexto, citações e veracidade exigem análise humana.'].join('\n');
    case LabDomain.multimedia:
      final v=input.split(',').map((s)=>int.tryParse(s.trim())).toList();
      if(v.length!=4 || v.any((x)=>x==null) || v[0]!<=0 || v[0]!>384000 ||
          ![8,16,24,32].contains(v[1]) || v[2]!<=0 || v[2]!>32 || v[3]!<0 || v[3]!>1000000000000) {
        throw const FormatException('Use taxa PCM positiva, 8/16/24/32 bits, 1 a 32 canais e bytes não negativos.');
      }
      final frame=v[1]!~/8*v[2]!;
      final remainder=v[3]!%frame;
      if(remainder!=0) {
        return 'ALERTA: '+frame.toString()+' bytes por quadro; '+remainder.toString()+
            ' byte(s) remanescente(s). Duração não certificada: parâmetros incompatíveis com quadros completos.';
      }
      final r=MultimediaExecutor.inspectAudioProperties(sampleRateHz:v[0]!,bitDepth:v[1]!,channels:v[2]!,totalAudioBytes:v[3]!);
      return 'Bytes por quadro: '+frame.toString()+
          '\nBytes por segundo: '+(frame*v[0]!).toString()+
          '\nDuração teórica: '+r.durationSeconds.toStringAsFixed(6)+' s\nSomente PCM sem cabeçalhos.';
  }
}
