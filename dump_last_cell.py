import json
d = json.load(open(r'D:\Documents\Dev\projects\new-bi-project\notebooks\research_ozon_api.ipynb', encoding='utf-8'))
c = d['cells'][22]
for line in c['source']:
    print(line, end='')