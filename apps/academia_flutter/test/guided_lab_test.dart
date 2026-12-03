import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laboratory_core/laboratory_core.dart';
import 'package:academia_flutter/labs/guided_lab_catalog.dart';
import 'package:academia_flutter/labs/guided_lab_engine.dart';
import 'package:academia_flutter/labs/guided_lab_panel.dart';

void main(){
  GuidedLab lab(String id)=>guidedLabs.firstWhere((l)=>l.id==id);
  test('21 unique complete workshops, three levels in each domain',(){
    expect(guidedLabs.length,21);
    expect(guidedLabs.map((l)=>l.id).toSet().length,21);
    for(final d in LabDomain.values){
      final group=guidedLabs.where((l)=>l.domain==d).toList();
      expect(group.map((l)=>l.level).toSet(),{'Iniciante','Intermediário','Avançado'});
      for(final l in group){
        expect(l.chapter,inInclusiveRange(1,113));
        expect(l.steps.length,greaterThanOrEqualTo(3));
        expect(l.options.length,3);
        expect(l.feedback.length,l.options.length);
        expect(l.correct,inInclusiveRange(0,l.options.length-1));
        expect(l.conclusion,isNotEmpty);
      }
    }
  });
  final expected={
    'TEL01':'ERB_A: 2 registro(s); 75 s',
    'TEL02':'ERB_A: 2 registro(s); 20 s',
    'TEL03':'ALERTA: chave call_id repetida: A1',
    'DIG01':'Resumos iguais.',
    'DIG02':'Resumos diferentes.',
    'DIG03':'Resumos iguais.',
    'MAT01':'P(H|+) = 66.67%',
    'MAT02':'P(H|+) = 16.67%',
    'MAT03':'P(H|+) = 66.67%',
    'SQL01':'1 | A\n2 | B',
    'SQL02':'4 | 3 | 1',
    'SQL03':'NULL | 1\nrecebido | 2\nrevisao | 1',
    'INF01':'-rw-r--r--',
    'INF02':'-rw-------',
    'INF03':'-rwxr-xr-x',
    'LIN01':'Atenuação: Acho que',
    'LIN02':'Certeza expressa: Com certeza',
    'LIN03':'Negação: nunca',
    'AUD01':'Duração teórica: 2.000000 s',
    'AUD02':'Duração teórica: 10.000000 s',
    'AUD03':'1 byte(s) remanescente(s)',
  };
  for(final entry in expected.entries){
    test('case '+entry.key+' reproduces its reference result',(){
      final l=lab(entry.key);
      expect(executeGuidedLab(l,l.input),contains(entry.value));
    });
  }
  test('experimental hash keeps spaces and rejects malformed input',(){
    expect(executeGuidedLab(lab('DIG02'),'A\nA '),contains('Resumos diferentes.'));
    expect(executeGuidedLab(lab('DIG02'),'A\nA'),contains('Resumos iguais.'));
    expect(()=>executeGuidedLab(lab('DIG02'),'A'),throwsFormatException);
  });
  test('invalid parameters never produce a misleading calculation',(){
    expect(()=>executeGuidedLab(lab('MAT01'),'NaN,0.9,0.9'),throwsFormatException);
    expect(()=>executeGuidedLab(lab('MAT01'),'0,1,1'),throwsFormatException);
    expect(()=>executeGuidedLab(lab('INF01'),'789'),throwsFormatException);
    expect(()=>executeGuidedLab(lab('AUD01'),'0,16,2,352800'),throwsFormatException);
    expect(()=>executeGuidedLab(lab('SQL01'),'DROP TABLE lab_data'),throwsFormatException);
    expect(()=>executeGuidedLab(lab('SQL01'),'SELECT * FROM lab_data; DELETE FROM lab_data'),throwsFormatException);
    expect(()=>executeGuidedLab(lab('TEL01'),'bad header\nwrong'),throwsFormatException);
  });
  test('corrected synthetic copy can be reprocessed without changing original',(){
    final l=lab('TEL03');
    final lines=l.input.split('\n');
    final edited=[lines[0],lines[1],lines[3]].join('\n');
    expect(executeGuidedLab(l,edited),contains('ERB_A: 2 registro(s); 75 s'));
    expect(executeGuidedLab(l,l.input),contains('Agregação suspensa'));
  });
  test('free hash uses exact UTF-8 bytes, including spaces and newlines',(){
    for(final input in ['', 'A', ' A ', 'A\n', 'ação']){
      final bytes=utf8.encode(input);
      final output=executeFreeLab(LabDomain.digitalForensics,input);
      expect(output,contains(sha256.convert(bytes).toString()));
      expect(output,contains(bytes.length.toString()+' bytes'));
    }
  });
  test('free and guided validators reject invalid probabilities, modes and PCM parameters',(){
    for(final d in [LabDomain.mathematics,LabDomain.informatics,LabDomain.multimedia]){
      final l=guidedLabs.firstWhere((x)=>x.domain==d);
      expect(executeFreeLab(d,l.input),executeGuidedLab(l,l.input));
    }
    expect(()=>executeFreeLab(LabDomain.mathematics,'0,1,1'),throwsFormatException);
    expect(()=>executeFreeLab(LabDomain.mathematics,'NaN,0.9,0.9'),throwsFormatException);
    expect(()=>executeFreeLab(LabDomain.informatics,'789'),throwsFormatException);
    expect(()=>executeFreeLab(LabDomain.multimedia,'0,16,2,1'),throwsFormatException);
    expect(executeFreeLab(LabDomain.multimedia,'48000,16,2,192001'),contains('ALERTA'));
    expect(()=>executeFreeLab(LabDomain.programming,'DELETE FROM lab_data'),throwsFormatException);
  });
  test('CDR dates cannot silently normalize, and coordinate columns remain supported',(){
    final valid=lab('TEL01').input;
    for(final value in ['2026-02-30T10:00:00Z','2026-01-01T25:00:00Z','2026-01-01T10:60:00Z','2026-01-01T10:00:00']){
      expect(()=>executeFreeLab(LabDomain.telephony,valid.replaceFirst('2026-01-01T10:00:00Z',value)),throwsFormatException);
    }
    final lines=valid.split('\n');
    final extended=[lines.first+',latitude,longitude',for(final row in lines.skip(1)) row+',-19.92,-43.94'].join('\n');
    expect(executeFreeLab(LabDomain.telephony,extended),contains('ERB_A: 2 registro(s); 75 s'));
    expect(()=>executeFreeLab(LabDomain.telephony,extended.replaceFirst('-19.92','91')),throwsFormatException);
    expect(()=>executeFreeLab(LabDomain.telephony,lab('TEL03').input.replaceFirst('2026-01-01T10:05:00Z','bad')),throwsFormatException);
  });
  testWidgets('guided workflow requires original calculation and correct answer, saves conclusion',(tester) async {
    SharedPreferences.setMockInitialValues({});
    final calls=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(
      child:GuidedLabPanel(onRecord:(l,i,o)async{calls.add(l.id);}),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Oficinas guiadas'),findsOneWidget);
    expect(find.text('Execute primeiro os dados originais para liberar a questão.'),findsOneWidget);
    expect(find.text('Registrar oficina'),findsNothing);
    Future<void> tapText(String text) async {
      final f=find.text(text).first;
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }
    await tapText('Mostrar dica');
    expect(find.text(guidedLabs.first.hint),findsOneWidget);
    await tapText('Executar cálculo');
    expect(calls,['TEL01']);
    await tapText(guidedLabs.first.options[1]);
    await tapText('Corrigir resposta');
    expect(find.text('Reveja sua resposta'),findsOneWidget);
    expect(find.text('Registrar oficina'),findsNothing);
    await tapText(guidedLabs.first.options[0]);
    await tapText('Corrigir resposta');
    expect(find.text('Resposta correta'),findsOneWidget);
    final note=find.widgetWithText(TextField,'Minha conclusão pericial');
    await tester.ensureVisible(note);
    await tester.enterText(note,'Dois registros em ERB_A, 75 s; não determina usuário.');
    await tester.pumpAndSettle();
    // Hide keyboard before scrolling to the save button.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tapText('Registrar oficina');
    final prefs=await SharedPreferences.getInstance();
    expect(prefs.getString('guided_lab_v1_TEL01'),contains('75 s'));
    expect(find.textContaining('1 de 21 oficinas registradas'),findsOneWidget);
  });
}
