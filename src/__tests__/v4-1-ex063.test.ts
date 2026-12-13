import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {en,ar} from '../i18n/translations';
const ui=readFileSync('src/components/ExamMatrixImporter.tsx','utf8');
const mapping=ui.slice(ui.indexOf('{mappingRows.length>0'),ui.indexOf('{Object.values(mappings.teacher)'));
const shared=readFileSync('src/components/ui/SearchableSelect.tsx','utf8');
test('mapping uses the existing controlled searchable selector for both identity kinds',()=>{
  assert.match(ui,/import \{ SearchableSelect \} from '\.\/ui\/SearchableSelect'/);
  assert.match(mapping,/<SearchableSelect[^>]*value=\{selected\}[^>]*onChange=\{updateMapping\}[^>]*options=\{options\}/);
  assert.doesNotMatch(mapping,/<select\b/);
  assert.match(mapping,/master\.teachers\.filter\(x=>x\.is_active\)/);
  assert.match(mapping,/master\.classes\.filter\(x=>x\.is_active\)/);
  assert.match(mapping,/n\.candidates\.includes\(b\.value\)/);
});
test('mapping selection and per-row reset invalidate confirmation and preview page',()=>{
  assert.match(mapping,/\[key\]:id/);
  assert.match(mapping,/setConfirmed\(false\);setPage\(0\)/);
  assert.match(mapping,/onClick=\{\(\)=>updateMapping\(''\)\}/);
  assert.match(mapping,/disabled=\{busy\}/);
  assert.match(shared,/onChange\(option\.value\)/);
  assert.match(shared,/setQuery\(event\.target\.value\)/);
  assert.doesNotMatch(shared,/onChange\(event\.target\.value\)/);
});
test('teacher and class search placeholders have English and Arabic translations',()=>{
  for(const k of ['Cari Nama Guru... (Autocomplete)','Cari kelas...','Reset']){assert.ok(en[k],k);assert.ok(ar[k],k);}
});
