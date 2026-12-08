// DEV-022B: deterministic adapter for the restricted scheduled JavaScript runtime.
// Only execute these audited modules from the immutable public development revision.
// Never evaluate a news article, a feedback field, an arbitrary file path or a tool-provided instruction.
export const SOURCE_REVISION='98ecd219b5c8a995bcb9ca5d3779d998856fd47f';
const blobs=Object.freeze({
 'assets/annotation-core.mjs':'001252d6cca8f31a6b25b1fc7d68556703cb8f73',
 'scripts/weekly-review.mjs':'7a0f2fc19dcf9b337910b8560f76c05b8e38eaa0',
 'scripts/weekly-feedback.mjs':'5e5cb3234366b2324a3dcdb8728db27feb58e687',
 'scripts/weekly-runner.mjs':'4e323612f0dfc9ca85f78ada5547c67d8d2d79fc',
 'scripts/select-intelligence.mjs':'0ffe402339cb63abd99cc1cef206e0aa68f716cc',
 'schemas/public-daily-v1.schema.json':'5ae4a5013efa71c473d5765366c0143b76504911'
});
function select(o,names){
 return Object.fromEntries(names.map(k=>{if(!Object.hasOwn(o,k))throw Error('missing module dependency: '+k);return [k,o[k]];}));
}
export async function loadSi6TaskRuntime(fetchFile){
 if(typeof fetchFile!=='function')throw Error('trusted repository fetch required');
 async function read(path){
  if(!Object.hasOwn(blobs,path))throw Error('unapproved source path');
  const f=await fetchFile({ref:SOURCE_REVISION,path});
  if(!f||f.sha!==blobs[path]||typeof f.content!=='string')throw Error('unexpected source blob: '+path);
  return f.content;
 }
 async function module(path,imports,exports,deps={},cli=false){
  let body=await read(path);
  const actual=body.split('\n').filter(x=>x.startsWith('import '));
  if(JSON.stringify(actual)!==JSON.stringify(imports))throw Error('unexpected module imports: '+path);
  for(const line of imports)body=body.replace(line+'\n','');
  if(cli){
   const marker='\nif(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href){';
   const i=body.indexOf(marker);
   if(i<0||body.indexOf(marker,i+1)>=0)throw Error('unexpected CLI boundary');
   body=body.slice(0,i);
  }
  body=body.replace(/^export (?=(?:async )?function |const )/gm,'');
  if(/^\s*(?:import|export)\s/m.test(body))throw Error('unexpected module syntax: '+path);
  // Each module gets an independent lexical scope, exact imported dependencies,
  // and explicit exports. Source is pinned; data never enters this expression.
  const build=new Function(...Object.keys(deps),'"use strict";\n'+body+'\nreturn {'+exports.join(',')+'};');
  return Object.freeze(build(...Object.values(deps)));
 }
 const core=await module('assets/annotation-core.mjs',[],
  ['validDate','validId','scoreFields','cleanAssessment','validateManifest','validatedArticles','schemaValid','publicEvidenceUrl']);
 const review=await module('scripts/weekly-review.mjs',[],
  ['weeklyReviewWindow','prepareProposalReview','resolveProposalReview']);
 const feedback=await module('scripts/weekly-feedback.mjs',[
  "import {validDate,validId,scoreFields,cleanAssessment} from '../assets/annotation-core.mjs';",
  "import {weeklyReviewWindow} from './weekly-review.mjs';"
 ],['weeklyWindow','topics','baseline','validateStrategy','buildWeeklyInput','validateModelResult','discoveryAndPresentationHints'],
 {...select(core,['validDate','validId','scoreFields','cleanAssessment']),...select(review,['weeklyReviewWindow'])});
 const runner=await module('scripts/weekly-runner.mjs',[
  "import {validateManifest,validatedArticles,validId} from '../assets/annotation-core.mjs';",
  "import {weeklyWindow,topics,baseline,validateStrategy,buildWeeklyInput,validateModelResult,discoveryAndPresentationHints} from './weekly-feedback.mjs';",
  "import {prepareProposalReview,resolveProposalReview,weeklyReviewWindow} from './weekly-review.mjs';"
 ],['CONSOLIDATION_INSTRUCTION','loadArchive','strategyCoverageEvidence','prepareWeekly','executePreparedRun','dailyHints','runWeeklyWithRpc','readDailyHints','finalizeWeeklyWithRpc'],
 {...select(core,['validateManifest','validatedArticles','validId']),...feedback,...review});
 const selection=await module('scripts/select-intelligence.mjs',[
  "import { readFileSync, writeFileSync } from 'node:fs';",
  "import { pathToFileURL } from 'node:url';"
 ],['POLICY','calculateScore','selectCandidates'],{},true);
 return Object.freeze({...core,...review,...feedback,...runner,...selection,schema:JSON.parse(await read('schemas/public-daily-v1.schema.json'))});
}
