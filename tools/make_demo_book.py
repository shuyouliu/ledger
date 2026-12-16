# -*- coding: utf-8 -*-
"""生成上架截图用的演示账本：3 个合伙人、跨两个月、4 条虚拟账号。

用法：
  python -X utf8 tools/make_demo_book.py <输入 books.json> <输出 books.json>
"""
import json
import sys
import time
from datetime import datetime

BOOK_NAME = '演示账目'
BOOK_ID = 'bdemo'
MEMBERS = [('A', '阿三'), ('B', '瓜皮'), ('C', '老王')]
CATS = ['房租', '工资', '餐饮', '杂项']


def ms(y, m, d, hh=9, mm=0):
    return int(datetime(y, m, d, hh, mm).timestamp() * 1000)


ENTRIES = [
    # id, 时间, 分, 分类, 备注, 成员, 类型, 转给
    (1, ms(2026, 9, 5, 10, 0), 720000, '工资', '月度工资', 'A', 'income', ''),
    (2, ms(2026, 9, 10, 9, 20), -230000, '房租', '九月房租', 'A', 'expense', ''),
    (3, ms(2026, 10, 5, 10, 0), 750000, '工资', '月度工资', 'A', 'income', ''),
    (4, ms(2026, 10, 12, 19, 0), -68000, '餐饮', '聚餐', 'A', 'expense', ''),
    (5, ms(2026, 11, 3, 9, 20), -240000, '房租', '十一月房租', 'A', 'expense', ''),
    (6, ms(2026, 11, 5, 10, 0), 780000, '工资', '月度工资', 'A', 'income', ''),
    (7, ms(2026, 11, 8, 19, 30), -23800, '餐饮', '月末聚餐', 'B', 'expense', ''),
    (8, ms(2026, 12, 2, 9, 20), -120000, '房租', '本月房租', 'A', 'expense', ''),
    (9, ms(2026, 12, 10, 10, 0), 850000, '工资', '月度工资', 'A', 'income', ''),
    (10, ms(2026, 12, 11, 19, 30), -38600, '餐饮', '团队聚餐', 'B', 'expense', ''),
    (11, ms(2026, 12, 11, 20, 10), -16800, '餐饮', '下班晚饭', 'A', 'expense', ''),
    (12, ms(2026, 12, 12, 15, 20), -8900, '杂项', '停车费', 'A', 'expense', ''),
    (13, ms(2026, 12, 12, 14, 0), -52000, '餐饮', '加班夜宵', 'C', 'expense', ''),
    (14, ms(2026, 12, 13, 18, 40), -26800, '餐饮', '买菜', 'A', 'expense', ''),
    (15, ms(2026, 12, 15, 10, 0), 300000, '杂项', '启动资金', 'A', 'capital', ''),
    (16, ms(2026, 12, 15, 10, 5), 200000, '杂项', '启动资金', 'B', 'capital', ''),
    (17, ms(2026, 12, 15, 10, 10), 100000, '杂项', '启动资金', 'C', 'capital', ''),
]

NOW = int(time.time() * 1000)

ACCOUNTS = [
    (1, 'asan_demo', 'demo1234', '工作号', False, 1, [
        (ms(2026, 12, 2, 10, 0), '新建', '初始登记', False),
    ]),
    (2, '13800000000', 'demo1234', '收款用', False, 2, [
        (ms(2026, 12, 4, 10, 0), '新建', '初始登记', False),
    ]),
    (3, 'demo@example.com', 'demo1234', '注册用', True, 3, [
        (ms(2026, 12, 6, 10, 0), '新建', '初始登记', False),
        (ms(2026, 12, 9, 10, 0), '卖出', '已转出', True),
    ]),
    (4, 'demo_player', 'demo1234', '小号', False, 4, [
        (ms(2026, 12, 11, 10, 0), '新建', '初始登记', False),
    ]),
]


def build() -> dict:
    entries = []
    for eid, ts, cents, cat, note, member, kind, to in ENTRIES:
        entries.append({
            'id': eid, 'cents': cents, 'cat': cat, 'note': note, 'ts': ts,
            'member': member, 'kind': kind, 'toMember': to,
        })
    entries.sort(key=lambda e: (-e['ts'], -e['id']))
    accounts = []
    for aid, acc, pwd, note, sold, _, logs in ACCOUNTS:
        accounts.append({
            'id': aid, 'account': acc, 'password': pwd, 'note': note,
            'sold': sold, 'createdAt': logs[0][0],
            'logs': [{'ts': t, 'action': a, 'note': n, 'sold': s} for t, a, n, s in logs],
        })
    return {
        'version': 1,
        'categories': CATS,
        'members': [{'id': mid, 'name': name} for mid, name in MEMBERS],
        'entries': entries,
        'accounts': accounts,
        'nextId': len(entries) + 1,
        'privacyAgreed': True,
    }


def main() -> int:
    if len(sys.argv) < 3:
        print('usage: make_demo_book.py <in.json> <out.json>')
        return 2
    src, dst = sys.argv[1], sys.argv[2]
    with open(src, 'r', encoding='utf-8') as f:
        data = json.load(f)
    books = [b for b in data.get('books', []) if b.get('id') != BOOK_ID]
    books.append({'id': BOOK_ID, 'name': BOOK_NAME, 'data': build()})
    data['books'] = books
    data['currentId'] = BOOK_ID
    with open(dst, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False)

    # 顺带把余额算出来，方便核对截图上的数字
    bal = {m: 0 for m, _ in MEMBERS}
    pool = 0
    for e in ENTRIES:
        if e[6] == 'transfer':
            if e[2] < 0:
                bal[e[5]] += e[2]
                bal[e[7]] += -e[2]
        else:
            bal[e[5]] += e[2]
            pool += e[2]
    print('books=%d current=%s' % (len(books), BOOK_ID))
    for mid, name in MEMBERS:
        print('  %s 余额 %d 分 = %.2f 元' % (name, bal[mid], bal[mid] / 100))
    print('  总余额 %d 分 = %.2f 元' % (pool, pool / 100))
    return 0


if __name__ == '__main__':
    sys.exit(main())
