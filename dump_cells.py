import json, os
base = r'D:\Documents\Dev\projects\new-bi-project'
d = json.load(open(os.path.join(base, 'notebooks', 'research_ozon_api.ipynb'), encoding='utf-8'))
cells = d['cells']
for i, c in enumerate(cells):
    if i < 5 or i > 14:
        continue
    outs = c.get('outputs', [])
    print(f'\n##### CELL {i} id={c.get("id")} outputs={len(outs)}')
    for o in outs:
        t = o.get('output_type')
        if t == 'stream':
            txt = ''.join(o.get('text', []))
            print('STREAM len', len(txt))
        elif t == 'execute_result':
            data = o.get('data', {})
            print('EXEC_RESULT keys', list(data.keys()))
        elif t == 'error':
            print('ERROR', o.get('ename'), o.get('evalue'))