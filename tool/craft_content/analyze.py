#!/usr/bin/env python3
"""Offline grid nesting. CP-SAT proposes; shared Dart polygons certify.

No player assistance and no content edits. An unresolved search is not a proof.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time
from collections import defaultdict

ROOT = Path(__file__).resolve().parents[2]

class Oracle:
    def __init__(self, dart, compiled=None):
        self.process = subprocess.Popen([dart, str(ROOT/'tool/craft_content/packing.dart'),str(compiled or ROOT/'assets/craft_content/compiled')], cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    def request(self, **request):
        self.process.stdin.write(json.dumps(request)+'\n')
        self.process.stdin.flush()
        line = self.process.stdout.readline()
        if not line:
            raise RuntimeError('Geometry oracle exited')
        value = json.loads(line)
        if 'error' in value:
            raise ValueError(value['error'])
        return value
    def close(self):
        self.process.stdin.close()
        self.process.wait(timeout=10)


def dependency_key(job):
    refs = set()
    content = []
    def visit(ref):
        key = f"{ref['id']}@{ref['revision']}"
        if key in refs:
            return
        refs.add(key)
        raw = (ROOT/f'assets/craft_content/compiled/{key}.json').read_bytes()
        content.append((key, raw.decode()))
        for slot in json.loads(raw).get('slots', []):
            visit(slot['part'])
    for d in job['demands']:
        visit(d['craft'])
    tools = [Path(__file__), ROOT/'tool/craft_content/packing.dart', *sorted((ROOT/'lib/craft_content').glob('*.dart'))]
    # Generated catalog contains unrelated definitions; dependencies above already pin geometry.
    digest = hashlib.sha256(json.dumps([job, sorted(content)], sort_keys=True).encode())
    for p in tools:
        if p.name != 'generated.dart':
            digest.update(p.read_bytes())
    import ortools
    digest.update(ortools.__version__.encode())
    return digest.hexdigest()


def baseline(data):
    """Deliberately simple bounding-box first fit, with quarter-turns."""
    shelves, placements = [], []
    width, height = data['paper']['width'], data['paper']['height']
    for piece in data['pieces']:
        kind = data['types'][piece['ref']]
        found = None
        for sheet, shelf in enumerate(shelves):
            if shelf['color'] != piece['color']:
                continue
            for c in kind['candidates']:
                w, h = kind['bounds'][::(-1 if c['turn'] % 2 else 1)]
                x, y = c['x'], c['y']
                if all(x+w <= a or a+aw <= x or y+h <= b or b+bh <= y for a,b,aw,bh in shelf['boxes']):
                    found = (sheet, c, w, h)
                    break
            if found:
                break
        if found is None:
            if not kind['candidates']:
                return None
            c = kind['candidates'][0]
            w,h=kind['bounds'][::(-1 if c['turn']%2 else 1)]
            shelves.append({'color':piece['color'],'boxes':[]})
            found=(len(shelves)-1,c,w,h)
        sheet,c,w,h=found
        shelves[sheet]['boxes'].append((c['x'],c['y'],w,h))
        placements.append({'id':piece['id'],'sheet':sheet,**{k:c[k] for k in ('x','y','turn')}})
    return placements


def solve_color(oracle, job, data, pieces, sheet_count, deadline):
    from ortools.sat.python import cp_model
    model=cp_model.CpModel()
    choices=[]
    cells=defaultdict(list)
    previous={}
    for i,p in enumerate(pieces):
        candidates=data['types'][p['ref']]['candidates']
        row=[]
        for sheet in range(sheet_count):
            for ci,c in enumerate(candidates):
                v=model.new_bool_var(f'p{i}s{sheet}c{ci}')
                row.append((v,sheet,ci))
                for cell in c['cells']:
                    cells[sheet,cell].append(v)
        if not row:
            return None,'infeasible_grid',0
        model.add_exactly_one([v for v,_,_ in row])
        rank=model.new_int_var(0,len(row)-1,f'rank{i}')
        model.add(rank==sum(index*v for index,(v,_,_) in enumerate(row)))
        # Identical pieces are interchangeable; order their placements only.
        if p['ref'] in previous:
            model.add(rank > previous[p['ref']])
        previous[p['ref']]=rank
        choices.append(row)
    for values in cells.values():
        if len(values)>1:
            model.add_at_most_one(values)
    iterations=0
    while time.monotonic()<deadline:
        solver=cp_model.CpSolver()
        solver.parameters.max_time_in_seconds=max(.01,deadline-time.monotonic())
        solver.parameters.num_search_workers=1
        solver.parameters.random_seed=17
        status=solver.solve(model)
        if status==cp_model.INFEASIBLE:
            return None,'infeasible_grid',iterations
        if status not in (cp_model.OPTIMAL,cp_model.FEASIBLE):
            return None,'unresolved',iterations
        selected=[next((v,s,ci) for v,s,ci in row if solver.boolean_value(v)) for row in choices]
        placements=[]
        for p,(_,sheet,ci) in zip(pieces,selected):
            c=data['types'][p['ref']]['candidates'][ci]
            placements.append({'id':p['id'],'sheet':sheet,**{k:c[k] for k in ('x','y','turn')}})
        # Verify the color subset as its own job, preserving expanded stable ids.
        subjob={'id':'verify','paper':job.get('paper',data['paper']), 'demands':[
            {'craft':dict(zip(('id','revision'),[p['ref'].rsplit('@',1)[0],int(p['ref'].rsplit('@',1)[1])])), 'color':p['color']} for p in pieces]}
        local=[{**p,'id':f'{i}/0'} for i,p in enumerate(placements)]
        result=oracle.request(op='verify',job=subjob,placements=local)
        if result['valid']:
            return placements,'feasible',iterations
        if result['issues']:
            raise RuntimeError(result['issues'])
        for a,b in result['conflicts']:
            model.add(selected[a][0]+selected[b][0]<=1)
        iterations+=1
    return None,'unresolved',iterations


def analyze(job,oracle,seconds):
    start=time.monotonic()
    data=oracle.request(op='prepare',job=job)
    initial=baseline(data)
    initial_check=oracle.request(op='verify',job=job,placements=initial) if initial else None
    best=[]
    outcomes={}
    colors=list(dict.fromkeys(p['color'] for p in data['pieces']))
    offset=0
    for color in colors:
        pieces=[p for p in data['pieces'] if p['color']==color]
        original=[p for p in initial or [] if p['id'] in {x['id'] for x in pieces}]
        upper=len({p['sheet'] for p in original}) if original else data['maxSheets']
        chosen=None
        status='unresolved'
        lower=data['areaLowerBounds'][color]
        bound=lower
        deadline=time.monotonic()+seconds/len(colors)
        for sheets in range(lower,min(upper,data['maxSheets'])+1):
            chosen,status,_=solve_color(oracle,job,data,pieces,sheets,deadline)
            if chosen:
                status='proven_minimum_grid'
                break
            if status=='unresolved':
                break
            bound=sheets+1
        if chosen is None and original and initial_check['valid']:
            chosen=original
            status='feasible_unresolved' if status=='unresolved' else 'feasible_outside_search_limit'
        if chosen:
            sheet_ids={s:i+offset for i,s in enumerate(sorted({p['sheet'] for p in chosen}))}
            best.extend({**p,'sheet':sheet_ids[p['sheet']]} for p in chosen)
            offset+=len(sheet_ids)
        outcomes[color]={'status':status,'lowerBoundSheets':bound,'areaLowerBoundSheets':lower}
    check=oracle.request(op='verify',job=job,placements=best)
    near_misses=[]
    keys=list(data['types'])
    for a in keys:
        for b in keys:
            if a>b:
                continue
            for axis,size in enumerate([data['paper']['width'],data['paper']['height']]):
                extent=data['types'][a]['bounds'][axis]+data['types'][b]['bounds'][axis]
                if 0<extent-size<=data['paper']['grid']*2:
                    near_misses.append({'parts':[a,b],'axis':'xy'[axis],'overhang':extent-size,'bboxOnly':True})
    return {'schema':1,'job':job,'outcomes':outcomes,'placements':best,'metrics':check,'baseline':{'placements':initial,'metrics':initial_check},'nearMisses':near_misses,'elapsedSeconds':round(time.monotonic()-start,3),'scope':'Authored grid translations and quarter-turn rotations; no resizing or mirroring.'}


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('jobs',nargs='+',type=Path)
    parser.add_argument('--dart',default=os.environ.get('DART','dart'))
    parser.add_argument('--seconds',type=float,default=20)
    parser.add_argument('--output',type=Path,default=ROOT/'assets/craft_content/reports')
    parser.add_argument('--refresh',action='store_true')
    args=parser.parse_args()
    args.output.mkdir(parents=True,exist_ok=True)
    oracle=Oracle(args.dart)
    try:
        for path in args.jobs:
            job=json.loads(path.read_text())
            digest=dependency_key(job)
            target=args.output/f"{job['id']}.json"
            if target.exists() and not args.refresh:
                existing=json.loads(target.read_text())
                if existing.get('dependencyKey')==digest and existing.get('searchSeconds')==args.seconds:
                    print(f"{job['id']}: cached")
                    continue
            report=analyze(job,oracle,args.seconds)
            report.update(dependencyKey=digest,searchSeconds=args.seconds)
            target.write_text(json.dumps(report,indent=2)+'\n')
            print(f"{job['id']}: {report['metrics'].get('sheets','unresolved')} sheets; {report['outcomes']}")
    finally:
        oracle.close()

if __name__=='__main__':
    main()
