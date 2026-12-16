# -*- coding: utf-8 -*-
"""往真机的 books.json 里追加一本「测试账目」，用于核对出资/转账口径。

用法：
  python tools/make_test_book.py <输入 books.json> <输出 books.json>

生成的测试账目：
  A 出资 1000、B 出资 2000  -> 资金池 3000，累计出资 3000
  A 转给 B 1000              -> 资金池 2000，A 出资 1000/转出 1000，B 出资 2000/转出 0
"""
import json
import sys
import time

BOOK_NAME = '测试账目'
BOOK_ID = 'btestpool'


def build(now_ms: int) -> dict:
    # 三条记录，金额单位是分
    entries = [
        {'id': 1, 'cents': 100000, 'cat': '其他', 'note': 'A 出资', 'ts': now_ms - 3000,
         'member': 'A', 'kind': 'capital', 'toMember': ''},
        {'id': 2, 'cents': 200000, 'cat': '其他', 'note': 'B 出资', 'ts': now_ms - 2000,
         'member': 'B', 'kind': 'capital', 'toMember': ''},
        {'id': 3, 'cents': -100000, 'cat': '其他', 'note': 'A 转 B', 'ts': now_ms - 1000,
         'member': 'A', 'kind': 'transfer', 'toMember': 'B'},
    ]
    # 新的在前
    entries.sort(key=lambda e: (-e['ts'], -e['id']))
    return {
        'version': 1,
        'categories': ['其他', '餐饮', '交通', '工资'],
        'members': [{'id': 'A', 'name': 'A'}, {'id': 'B', 'name': 'B'}],
        'entries': entries,
        'accounts': [],
        'nextId': 4,
        'privacyAgreed': True,
    }


def main() -> int:
    if len(sys.argv) < 3:
        print('usage: make_test_book.py <in.json> <out.json>')
        return 2
    src, dst = sys.argv[1], sys.argv[2]
    with open(src, 'r', encoding='utf-8') as f:
        data = json.load(f)
    books = [b for b in data.get('books', []) if b.get('id') != BOOK_ID]
    books.append({'id': BOOK_ID, 'name': BOOK_NAME, 'data': build(int(time.time() * 1000))})
    data['books'] = books
    data['currentId'] = BOOK_ID
    with open(dst, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False)
    print('ok books=%d current=%s' % (len(books), BOOK_ID))
    return 0


if __name__ == '__main__':
    sys.exit(main())
