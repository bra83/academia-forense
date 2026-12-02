import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:academia_flutter/services/study_backup.dart';
import 'package:academia_flutter/labs/guided_lab_catalog.dart';
import 'package:academia_flutter/labs/guided_lab_engine.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('study backup excludes credentials and detects altered payload',() async {
    SharedPreferences.setMockInitialValues({'source_reader_page_10':2,'source_reader_font':19.0,'gemini_api_key':'private'});
    final p=await SharedPreferences.getInstance();
    final bytes=StudyBackup.encode(p);
    final data=StudyBackup.decode(bytes);
    expect(data['source_reader_page_10'],2);
    expect(data.containsKey('gemini_api_key'),isFalse);
    final changed=jsonDecode(utf8.decode(bytes)) as Map;
    changed['data']='{}';
    expect(()=>StudyBackup.decode(utf8.encode(jsonEncode(changed))),throwsFormatException);
  });
  test('restore merges notes, retains local settings and never resets completed lessons',() async {
    final a={'page':1,'start':0,'end':3,'text':'abc'};
    final b={'page':2,'start':0,'end':3,'text':'def'};
    SharedPreferences.setMockInitialValues({
      'source_reader_highlights_10':jsonEncode([a]),'source_reader_font':22.0,
      'source_reader_marks_10':['1'],'academia_lesson_correct_10':true,
    });
    final p=await SharedPreferences.getInstance();
    final data={'source_reader_highlights_10':jsonEncode([a,b]),
      'source_reader_font':15.0,'source_reader_marks_10':['2'],
      'academia_lesson_correct_10':false,'source_reader_page_10':7};
    await StudyBackup.merge(p,data);
    await StudyBackup.merge(p,data);
    expect(jsonDecode(p.getString('source_reader_highlights_10')!),[a,b]);
    expect(p.getDouble('source_reader_font'),22.0);
    expect(p.getStringList('source_reader_marks_10'),['1','2']);
    expect(p.getBool('academia_lesson_correct_10'),true);
    expect(p.getInt('source_reader_page_10'),7);
  });
  test('guided workshop records survive backup and restore, existing conclusions retained',() async {
    final l=guidedLabs.first;
    final key='guided_lab_v1_'+l.id;
    String record(String note)=>jsonEncode({
      'labId':l.id,'chapter':l.chapter,'input':l.input,
      'output':executeGuidedLab(l,l.input),'answer':l.correct,'conclusion':note
    });
    final a=record('Conclusão local'),b=record('Conclusão importada');
    SharedPreferences.setMockInitialValues({key:a,'guided_lab_v1_selected':l.id});
    final prefs=await SharedPreferences.getInstance();
    final backup=StudyBackup.decode(StudyBackup.encode(prefs));
    expect(backup[key],a);
    expect(backup['guided_lab_v1_selected'],l.id);
    await StudyBackup.merge(prefs,{key:b});
    expect(prefs.getString(key),a);
    await prefs.remove(key);
    await StudyBackup.merge(prefs,backup);
    expect(prefs.getString(key),a);
  });

}
