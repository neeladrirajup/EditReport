import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finaltake/main.dart';

void main(){
 testWidgets('Editing a day with a numeric camera count opens the day form',(tester) async {
  await tester.pumpWidget(const ProviderScope(child: MaterialApp(home:Editor('day',{'cameras':1,'shooting_date':'2026-12-26','location':'Hyderabad','prepared_by':'Kiran'},true))));
  expect(tester.takeException(),isNull);
  expect(find.text('Hyderabad'),findsOneWidget);
 });
 test('Case rules keep spaces, numbers and text selection',(){
  for(final key in ['name','card_number','clip_number']){
    expect(fieldCase(key,'a01-b'),'A01-B');
  }
  for(final key in ['production','director','dop']){
    expect(fieldCase(key,'surya raj '),'Surya Raj ');
  }
  expect(formatField('name',const TextEditingValue(text:'ab',selection:TextSelection.collapsed(offset:1))).selection.baseOffset,1);
 });
}
