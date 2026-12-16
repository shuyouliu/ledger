import json
import datetime

SRC = r'D:\mywork\ledger\.live.demo.json'
DST = r'D:\mywork\ledger\.shot.books.json'

root = json.load(open(SRC, encoding='utf-8'))
book = [b for b in root['books'] if b['id'] == 'bdemo'][0]
data = book['data']

TZ = datetime.timezone(datetime.timedelta(hours=8))


def ts(y, m, d, hh=12, mm=0):
    return int(datetime.datetime(y, m, d, hh, mm, tzinfo=TZ).timestamp() * 1000)


# (年,月,日, kind, 元, 分类, 备注, 成员, 转入方)
ROWS = [
    (2026, 12, 1, 'capital', 3000, '', '入伙出资', 'A', ''),
    (2026, 12, 1, 'capital', 2000, '', '入伙出资', 'B', ''),
    (2026, 12, 1, 'capital', 1000, '', '入伙出资', 'C', ''),
    (2026, 12, 2, 'expense', -1200, '房租', '本月房租', 'A', ''),
    (2026, 12, 5, 'expense', -2600, '进货', '收两个账号', 'A', ''),
    (2026, 12, 7, 'expense', -128, '餐饮', '路上买水', 'A', ''),
    (2026, 12, 8, 'transfer', -1500, '', '补池子', 'B', 'A'),
    (2026, 12, 9, 'expense', -268, '餐饮', '买菜', 'A', ''),
    (2026, 12, 10, 'income', 8500, '回款', '账号出售', 'A', ''),
    (2026, 12, 11, 'income', 3200, '回款', '代练结算', 'A', ''),
    (2026, 12, 12, 'expense', -386, '餐饮', '团队聚餐', 'B', ''),
    (2026, 11, 5, 'expense', -1200, '房租', '十一月房租', 'A', ''),
    (2026, 11, 6, 'income', 6800, '回款', '账号出售', 'A', ''),
    (2026, 11, 8, 'expense', -238, '餐饮', '月末聚餐', 'A', ''),
    (2026, 10, 5, 'expense', -1200, '房租', '十月房租', 'A', ''),
    (2026, 10, 9, 'income', 5200, '回款', '代练结算', 'A', ''),
    (2026, 9, 5, 'expense', -1200, '房租', '九月房租', 'A', ''),
    (2026, 9, 12, 'income', 4800, '回款', '账号出售', 'A', ''),
]

entries = []
for i, (y, m, d, kind, yuan, cat, note, member, to) in enumerate(ROWS, start=1):
    entries.append({
        'id': i,
        'cents': int(round(yuan * 100)),
        'cat': cat,
        'note': note,
        'ts': ts(y, m, d, 10 + i % 9, i * 3 % 60),
        'member': member,
        'kind': kind,
        'toMember': to,
    })

data['entries'] = entries
data['nextId'] = len(entries) + 1
data['categories'] = ['房租', '进货', '餐饮', '回款']
data['members'] = [
    {'id': 'A', 'name': '阿三'},
    {'id': 'B', 'name': '瓜皮'},
    {'id': 'C', 'name': '老王'},
]
data['privacyAgreed'] = True

# 让演示账目排在最前并作为当前账本，另外补两本干净账目撑起「多账目」截图
root['currentId'] = 'bdemo'


def side_book(bid, name, rows):
    es = []
    for i, (y, m, d, kind, yuan, cat, note, member, to) in enumerate(rows, start=1):
        es.append({
            'id': i,
            'cents': int(round(yuan * 100)),
            'cat': cat,
            'note': note,
            'ts': ts(y, m, d, 11, i * 5 % 60),
            'member': member,
            'kind': kind,
            'toMember': to,
        })
    return {
        'id': bid,
        'name': name,
        'data': {
            'version': 1,
            'categories': ['房租', '餐饮', '回款'],
            'members': [{'id': 'A', 'name': '阿三'}, {'id': 'B', 'name': '瓜皮'}],
            'entries': es,
            'accounts': [],
            'nextId': len(es) + 1,
            'privacyAgreed': True,
        },
    }


side1 = side_book('bshot2', '示例账目', [
    (2026, 12, 3, 'expense', -800, '房租', '合租房租', 'A', ''),
    (2026, 12, 6, 'income', 2400, '回款', '帮朋友代练', 'A', ''),
    (2026, 11, 20, 'expense', -156, '餐饮', '周末火锅', 'B', ''),
])
side2 = side_book('bshot3', 'A账目', [
    (2026, 12, 4, 'expense', -420, '餐饮', '进货路上吃饭', 'A', ''),
    (2026, 12, 8, 'income', 1500, '回款', '卖了一件装备', 'A', ''),
])

root['books'] = [book, side1, side2]

json.dump(root, open(DST, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))

cap = {m: 0 for m in ('A', 'B', 'C')}
for e in entries:
    if e['kind'] == 'capital':
        cap[e['member']] += e['cents']
    elif e['kind'] == 'transfer':
        cap[e['member']] += e['cents']
        cap[e['toMember']] -= e['cents']
    else:
        cap[e['member']] += e['cents']
print('entries:', len(entries))
print('balance:', {k: round(v / 100, 2) for k, v in cap.items()}, 'total:', round(sum(cap.values()) / 100, 2))
print('accounts:', len(data['accounts']))
