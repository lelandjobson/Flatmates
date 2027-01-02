#!/usr/bin/env python3
"""Bounded authoring experiment. Writes a report; never edits source definitions."""
import argparse
import itertools
import json
import os
from pathlib import Path
import subprocess
import tempfile
from analyze import Oracle, analyze, ROOT


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('config',type=Path)
    parser.add_argument('--dart',default=os.environ.get('DART','dart'))
    parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args()
    config=json.loads(args.config.read_text())
    limit=config.get('maxCandidates',12)
    if not 1<=limit<=64:
        raise ValueError('maxCandidates must be between 1 and 64')
    knobs=[]
    original={}
    for part in config['parts']:
        ref=part['craft'];name=f"{ref['id']}.v{ref['revision']}.json"
        source=json.loads((ROOT/'assets/craft_content/source'/name).read_text())
        if source.get('published',True):
            raise ValueError('Tune an unpublished revision')
        dims=source['net']['dimensions'];original[name]=dims
        for axis,(lo,hi) in enumerate(part['dimensionRanges']):
            step=part.get('step',5)
            if step<=0 or hi<lo or lo<0 or (hi-lo)/step>100:
                raise ValueError('Invalid bounded range')
            values=[lo+i*step for i in range(int((hi-lo)/step)+1)]
            values.sort(key=lambda v:(abs(v-dims[axis]),-v))
            knobs.append((name,axis,values))
    jobs=[json.loads((ROOT/path).read_text()) for path in config['jobs']]
    evaluations=[]
    with tempfile.TemporaryDirectory(prefix='flatmates-packing-') as temp:
        temp=Path(temp);sources=temp/'source';sources.mkdir()
        for p in (ROOT/'assets/craft_content/source').glob('*.json'):
            (sources/p.name).write_bytes(p.read_bytes())
        for values in itertools.islice(itertools.product(*(k[2] for k in knobs)),limit):
            dimensions={name:list(dims) for name,dims in original.items()}
            for (name,axis,_),value in zip(knobs,values):
                dimensions[name][axis]=value
            for name,dims in dimensions.items():
                value=json.loads((sources/name).read_text());value['net']['dimensions']=dims
                (sources/name).write_text(json.dumps(value))
            output=temp/'output'
            # Each iteration is a sandboxed catalog, never the runtime registry.
            subprocess.run([args.dart,str(ROOT/'tool/craft_content/compile.dart'),'--source',str(sources),'--output',str(output),'--dart-output',str(temp/'generated.dart')],cwd=ROOT,check=True,stdout=subprocess.DEVNULL)
            def area(dims):
                w,h,d=dims
                return w*h if d==0 else 2*(w*h+w*d+h*d)
            ratio=config.get('minPartAreaRatio',1)
            if any(area(dimensions[n])+1e-7<area(original[n])*ratio for n in original):
                evaluations.append({'dimensions':dimensions,'status':'below_material_floor'})
                continue
            oracle=Oracle(args.dart,output/'compiled')
            try:
                reports=[analyze(job,oracle,config.get('secondsPerJob',5)) for job in jobs]
            finally:
                oracle.close()
            valid=all(r['metrics']['valid'] for r in reports)
            change=sum(abs(v-o) for name,dims in dimensions.items() for v,o in zip(dims,original[name]))
            evaluations.append({'dimensions':dimensions,'status':'evaluated' if valid else 'unresolved','sheetTotal':sum(r['metrics'].get('sheets',999) for r in reports),'dimensionChange':change,'reports':reports})
    ranked=sorted((e for e in evaluations if e['status']=='evaluated'),key=lambda e:(e['sheetTotal'],e['dimensionChange']))
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps({'schema':1,'advisoryOnly':True,'config':config,'suggestion':ranked[0]['dimensions'] if ranked else None,'evaluations':evaluations},indent=2)+'\n')
    print(f'{len(evaluations)} bounded candidates; source unchanged')

if __name__=='__main__':
    main()
