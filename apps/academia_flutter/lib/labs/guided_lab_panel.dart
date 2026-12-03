import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laboratory_core/laboratory_core.dart';
import 'guided_lab_catalog.dart';
import 'guided_lab_engine.dart';

typedef GuidedRunRecorder = Future<void> Function(GuidedLab lab, String input, String output);

class GuidedLabPanel extends StatefulWidget {
  const GuidedLabPanel({super.key, this.onRecord, this.onOpenChapter, this.chapterAvailable});
  final GuidedRunRecorder? onRecord;
  final Future<void> Function(int)? onOpenChapter;
  final bool Function(int)? chapterAvailable;
  @override
  State<GuidedLabPanel> createState() => _GuidedLabPanelState();
}

class _GuidedLabPanelState extends State<GuidedLabPanel> {
  static const _prefix='guided_lab_v1_';
  GuidedLab _lab=guidedLabs.first;
  final _input=TextEditingController();
  final _conclusion=TextEditingController();
  final Set<String> _completed={};
  int? _answer;
  bool _checked=false, _hint=false, _busy=false, _experiment=false,
      _saving=false, _ready=false, _originalExecuted=false;
  String _output='', _notice='', _saveNotice='';
  String? _originalOutput;

  @override
  void initState(){
    super.initState();
    _input.text=_lab.input;
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    try {
      final prefs=await SharedPreferences.getInstance();
      if(!mounted)return;
      setState((){
        for(final lab in guidedLabs){
          try{
            final raw=prefs.getString(_prefix+lab.id);
            if(raw==null)continue;
            final data=jsonDecode(raw);
            if(data is Map && data['answer']==lab.correct &&
                data['input']==lab.input && data['conclusion'] is String &&
                (data['conclusion'] as String).trim().isNotEmpty){
              _completed.add(lab.id);
            }
          }catch(_){/* Ignore only the damaged individual record. */}
        }
        final savedId=prefs.getString('guided_lab_v1_selected');
        final matches=guidedLabs.where((x)=>x.id==savedId);
        if(matches.isNotEmpty){_lab=matches.first;_input.text=_lab.input;}
        _restoreConclusion(prefs);
        _ready=true;
      });
    }catch(_){
      if(mounted)setState((){_ready=true;_saveNotice='Progresso local indisponível.';});
    }
  }

  void _restoreConclusion(SharedPreferences prefs){
    if(!_completed.contains(_lab.id))return;
    final raw=prefs.getString(_prefix+_lab.id);
    if(raw==null)return;
    try {
      final data=jsonDecode(raw);
      if(data is Map && data['conclusion'] is String){
        _conclusion.text=data['conclusion'] as String;
      }
    }catch(_){/* No draft to restore. */}
  }

  Future<void> _choose(GuidedLab lab) async {
    if(_busy||_saving||lab.id==_lab.id)return;
    setState((){
      _lab=lab;_input.text=lab.input;_conclusion.clear();
      _answer=null;_checked=false;_hint=false;_experiment=false;
      _originalExecuted=false;_originalOutput=null;
      _output='';_notice='';_saveNotice='';
    });
    try{
      final prefs=await SharedPreferences.getInstance();
      await prefs.setString('guided_lab_v1_selected',lab.id);
      if(mounted&&_lab.id==lab.id)setState(()=>_restoreConclusion(prefs));
    }catch(_){if(mounted&&_lab.id==lab.id)setState(()=>_saveNotice='Seleção não salva.');}
  }

  Future<void> _run() async {
    if(_busy||_saving)return;
    final lab=_lab, input=_input.text;
    final original=input==lab.input;
    setState((){_busy=true;_output='';_notice='';_saveNotice='';});
    try{
      final result=executeGuidedLab(lab,input);
      if(!mounted)return;
      setState((){
        _output=result;
        if(original){_originalExecuted=true;_originalOutput=result;}
        _notice=original?'Dados do caso processados. Interprete o resultado abaixo.':
          'Experimento com dados alterados. O gabarito se refere somente ao caso original.';
      });
      if(widget.onRecord!=null){
        try{await widget.onRecord!(lab,input,result);}
        catch(_){if(mounted)setState(()=>_notice+=' O cálculo foi realizado, mas não foi gravado no histórico.');}
      }
    }catch(e){
      if(mounted)setState(()=>_notice='Entrada não processada: '+e.toString());
    }finally{if(mounted)setState(()=>_busy=false);}
  }

  void _resetInput(){
    setState((){
      _input.text=_lab.input;_experiment=false;
      _output=_originalOutput??'';_notice='';
    });
  }

  Future<void> _save() async {
    if(_saving||_busy||!_checked||_answer!=_lab.correct||
        !_originalExecuted||_conclusion.text.trim().isEmpty)return;
    final lab=_lab, note=_conclusion.text.trim();
    setState((){_saving=true;_saveNotice='';});
    try{
      final prefs=await SharedPreferences.getInstance();
      final ok=await prefs.setString(_prefix+lab.id,jsonEncode({
        'labId':lab.id,'chapter':lab.chapter,'input':lab.input,
        'output':_originalOutput,'answer':_answer,'conclusion':note,
        'savedAt':DateTime.now().toUtc().toIso8601String(),
        'assessment':'questão objetiva corrigida; conclusão de autoavaliação',
      }));
      if(!ok)throw StateError('Falha de gravação.');
      if(mounted)setState((){
        _completed.add(lab.id);
        _saveNotice='Oficina registrada. A conclusão escrita é de autoavaliação, não foi homologada.';
      });
    }catch(_){
      if(mounted)setState(()=>_saveNotice='Não foi possível salvar. Tente novamente.');
    }finally{if(mounted)setState(()=>_saving=false);}
  }

  @override
  void dispose(){_input.dispose();_conclusion.dispose();super.dispose();}

  Widget _section(String label, Widget child)=>Padding(
    padding:const EdgeInsets.only(top:16),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight:FontWeight.bold)),
      const SizedBox(height:6),child,
    ]));

  @override
  Widget build(BuildContext context){
    if(!_ready)return const Center(child:Padding(padding:EdgeInsets.all(16),child:CircularProgressIndicator()));
    final choices=guidedLabs.where((l)=>l.domain==_lab.domain).toList();
    final locked=_busy||_saving;
    return Card(child:Padding(padding:const EdgeInsets.all(16),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Oficinas guiadas',style:Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height:6),
        Text(_completed.length.toString()+' de '+guidedLabs.length.toString()+' oficinas registradas. Aprenda, execute e interprete. Todos os casos são fictícios.'),
        const SizedBox(height:8),
        LinearProgressIndicator(value:_completed.length/guidedLabs.length),
        const SizedBox(height:16),
        DropdownButtonFormField<LabDomain>(
          key:ValueKey('guided-lab-domain-'+_lab.domain.name),
          value:_lab.domain,isExpanded:true,
          decoration:const InputDecoration(labelText:'Área de estudo',border:OutlineInputBorder()),
          items:LabDomain.values.map((d)=>DropdownMenuItem(value:d,child:Text(d.displayName,overflow:TextOverflow.ellipsis))).toList(),
          onChanged:locked?null:(d){if(d!=null)_choose(guidedLabs.firstWhere((l)=>l.domain==d));}),
        const SizedBox(height:10),
        DropdownButtonFormField<String>(
          key:ValueKey('guided-lab-case-'+_lab.id),
          value:_lab.id,isExpanded:true,
          decoration:const InputDecoration(labelText:'Oficina e nível',border:OutlineInputBorder()),
          items:choices.map((l)=>DropdownMenuItem(value:l.id,child:Text(
            l.level+' — '+l.title+(_completed.contains(l.id)?' ✓':''),overflow:TextOverflow.ellipsis))).toList(),
          onChanged:locked?null:(id){if(id!=null)_choose(choices.firstWhere((l)=>l.id==id));}),
        const SizedBox(height:16),
        Text(_lab.level.toUpperCase()+' · '+_lab.id+' · CAPÍTULO '+_lab.chapter.toString(),
          style:Theme.of(context).textTheme.labelMedium),
        const SizedBox(height:6),
        Text(_lab.title,style:Theme.of(context).textTheme.titleLarge),
        _section('1. Situação-problema e objetivo',Text(_lab.context)),
        _section('2. Conceito e método',Text(_lab.method)),
        if(widget.onOpenChapter!=null)
          TextButton.icon(
            onPressed:locked||!(widget.chapterAvailable?.call(_lab.chapter)??true)?null:
              (){widget.onOpenChapter!(_lab.chapter);},
            icon:const Icon(Icons.menu_book_outlined),
            label:Text('Ler capítulo '+_lab.chapter.toString())),
        if(widget.chapterAvailable!=null&&!widget.chapterAvailable!(_lab.chapter))
          const Text('Importe o pacote que contém este capítulo na Biblioteca para abrir a leitura.'),
        _section('3. Procedimento',Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          for(var i=0;i<_lab.steps.length;i++)Padding(
            padding:const EdgeInsets.only(bottom:5),child:Text((i+1).toString()+'. '+_lab.steps[i])),
          TextButton.icon(onPressed:()=>setState(()=>_hint=!_hint),
            icon:const Icon(Icons.lightbulb_outline),label:Text(_hint?'Ocultar dica':'Mostrar dica')),
          if(_hint)Text(_lab.hint),
        ])),
        _section('4. Dados e execução',Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('Amostra didática. Não insira dados pessoais ou evidências reais.'),
          SwitchListTile(contentPadding:EdgeInsets.zero,
            title:const Text('Experimentar com outros dados'),
            subtitle:const Text('A correção objetiva usa a amostra original.'),
            value:_experiment,onChanged:locked?null:(v){
              if(v){setState(()=>_experiment=true);}else{_resetInput();}
            }),
          TextField(key:const ValueKey('guided-lab-input'),controller:_input,
            readOnly:!_experiment||locked,minLines:2,maxLines:8,
            autocorrect:false,enableSuggestions:false,
            decoration:const InputDecoration(labelText:'Entrada do caso',border:OutlineInputBorder()),
            onChanged:(_)=>setState((){_output='';_notice='';})),
          if(_experiment)TextButton(onPressed:locked?null:_resetInput,child:const Text('Restaurar dados originais')),
          const SizedBox(height:8),
          FilledButton.icon(onPressed:locked?null:_run,
            icon:const Icon(Icons.play_arrow),
            label:Text(_busy?'Executando...':'Executar cálculo')),
          if(_notice.isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(_notice)),
          if(_output.isNotEmpty)Container(
            margin:const EdgeInsets.only(top:8),padding:const EdgeInsets.all(12),
            width:double.infinity,
            decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(8)),
            child:SelectableText(_output,style:const TextStyle(fontFamily:'monospace',fontSize:13))),
        ])),
        _section('5. Interprete o caso original',Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          if(!_originalExecuted)const Text('Execute primeiro os dados originais para liberar a questão.'),
          if(_originalExecuted)...[
            if(_experiment)const Text('A questão abaixo permanece vinculada à execução original, não à variante editada.'),
            Text(_lab.question,style:const TextStyle(fontWeight:FontWeight.w600)),
            for(var i=0;i<_lab.options.length;i++)
              RadioListTile<int>(contentPadding:EdgeInsets.zero,value:i,groupValue:_answer,
                title:Text(_lab.options[i]),onChanged:locked?null:(v)=>setState((){_answer=v;_checked=false;_saveNotice='';})),
            FilledButton.tonal(onPressed:_answer==null||locked?null:()=>setState(()=>_checked=true),
              child:const Text('Corrigir resposta')),
            if(_checked&&_answer!=null)...[
              const SizedBox(height:8),
              Text(_answer==_lab.correct?'Resposta correta':'Reveja sua resposta',
                style:Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight:FontWeight.bold)),
              Text(_lab.feedback[_answer!]),
              if(_answer!=_lab.correct)const Text('Volte ao procedimento, use a dica e tente novamente.'),
            ],
          ],
        ])),
        if(_checked&&_answer==_lab.correct)
          _section('6. Redija a conclusão',Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Escreva com suas palavras: resultado observado, método, limites e o que não pode ser afirmado.'),
            const SizedBox(height:8),
            TextField(controller:_conclusion,readOnly:locked,minLines:3,maxLines:7,
              decoration:const InputDecoration(labelText:'Minha conclusão pericial',border:OutlineInputBorder()),
              onChanged:(_)=>setState(()=>_saveNotice='')),
            ExpansionTile(tilePadding:EdgeInsets.zero,title:const Text('Comparar com a conclusão de referência'),
              children:[Padding(padding:const EdgeInsets.only(bottom:12),child:Text(_lab.conclusion))]),
            FilledButton.icon(onPressed:locked||_conclusion.text.trim().isEmpty?null:_save,
              icon:const Icon(Icons.save_outlined),label:Text(_saving?'Salvando...':'Registrar oficina')),
          ])),
        if(_saveNotice.isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(_saveNotice)),
        const SizedBox(height:12),
        OutlinedButton.icon(
          onPressed:locked||guidedLabs.indexOf(_lab)==guidedLabs.length-1?null:
            ()=>_choose(guidedLabs[guidedLabs.indexOf(_lab)+1]),
          icon:const Icon(Icons.arrow_forward),label:const Text('Próxima oficina')),
      ])));
  }
}
