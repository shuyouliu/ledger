# -*- coding: utf-8 -*-
"""生成分账口径的测试账本，供真机逐笔录入和回归使用。

用法：
  python -X utf8 tools/make_case_book.py <输入 books.json> <输出 books.json> [0|full]

  stage=0     空账本（A、B 两个成员，三个分类，没有任何账目），用于手工逐步录入
  stage=full  完整 8 笔（A 出资 1000、支出 200、收入 500、转 B 300；
              B 出资 500、支出 100、收入 200、转 A 400），可直接导入复现

预期值见测试用例文档。
"""
import json
import sys
import time

BOOK_NAME = '测试账目'
BOOK_ID = 'btestcase'

# 金额单位是分
FULL = [
    # id, 分, 分类, 备注, 成员, 类型, 转给
    (1, 100000, '餐饮', 'A 出资', 'A', 'capital', ''),
    (2, -20000, '餐饮', 'A 支出', 'A', 'expense', ''),
    (3, 50000, '餐饮', 'A 收入', 'A', 'income', ''),
    (4, -30000, '餐饮', 'A 转 B', 'A', 'transfer', 'B'),
    (5, 50000, '餐饮', 'B 出资', 'B', 'capital', ''),
    (6, -10000, '餐饮', 'B 支出', 'B', 'expense', ''),
    (7, 20000, '餐饮', 'B 收入', 'B', 'income', ''),
    (8, -40000, '餐饮', 'B 转 A', 'B', 'transfer', 'A'),
]


def build(now_ms: int, full: bool) -> dict:
    entries = []
    if full:
        for i, (eid, cents, cat, note, member, kind, to) in enumerate(FULL):
            entries.append({
                'id': eid,
                'cents': cents,
                'cat': cat,
                'note': note,
                'ts': now_ms - (len(FULL) - i) * 60000,
                'member': member,
                'kind': kind,
                'toMember': to,
            })
        entries.sort(key=lambda e: (-e['ts'], -e['id']))
    return {
        'version': 1,
        'categories': ['餐饮', '交通', '其他'],
        'members': [{'id': 'A', 'name': 'A'}, {'id': 'B', 'name': 'B'}],
        'entries': entries,
        'accounts': [],
        'nextId': len(entries) + 1,
        'privacyAgreed': True,
    }


def main() -> int:
    if len(sys.argv) < 3:
        print('usage: make_case_book.py <in.json> <out.json> [0|full]')
        return 2
    src, dst = sys.argv[1], sys.argv[2]
    mode = sys.argv[3] if len(sys.argv) > 3 else '0'
    with open(src, 'r', encoding='utf-8') as f:
        data = json.load(f)
    books = [b for b in data.get('books', []) if b.get('id') != BOOK_ID]
    books.append({
        'id': BOOK_ID,
        'name': BOOK_NAME,
        'data': build(int(time.time() * 1000), mode == 'full'),
    })
    data['books'] = books
    data['currentId'] = BOOK_ID
    with open(dst, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False)
    print('ok mode=%s books=%d current=%s' % (mode, len(books), BOOK_ID))
    return 0


if __name__ == '__main__':
    sys.exit(main())
