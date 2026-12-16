# -*- coding: utf-8 -*-
"""往真机的 books.json 里写入一本「测试账目」，用于核对分账与余额口径。

用法：
  python -X utf8 tools/make_test_book.py <输入 books.json> <输出 books.json> [1|2|3]

阶段：
  1  A 出资 1000、B 出资 2000
     期望：A 视角 个人 1000 / 总 3000；B 视角 个人 2000 / 总 3000
  2  再加 A 支出 3000
     期望：A 视角 -2000 / 总 0；B 视角 2000 / 总 0
  3  再加 B 转给 A 2000
     期望：A 视角 0 / 总 0；B 视角 0 / 总 0
"""
import json
import sys
import time

BOOK_NAME = '测试账目'
BOOK_ID = 'btestpool'


def build(now_ms: int, stage: int) -> dict:
    # 金额单位是分
    entries = [
        {'id': 1, 'cents': 100000, 'cat': '其他', 'note': 'A 出资', 'ts': now_ms - 5000,
         'member': 'A', 'kind': 'capital', 'toMember': ''},
        {'id': 2, 'cents': 200000, 'cat': '其他', 'note': 'B 出资', 'ts': now_ms - 4000,
         'member': 'B', 'kind': 'capital', 'toMember': ''},
    ]
    if stage >= 2:
        entries.append(
            {'id': 3, 'cents': -300000, 'cat': '其他', 'note': 'A 支出', 'ts': now_ms - 3000,
             'member': 'A', 'kind': 'expense', 'toMember': ''})
    if stage >= 3:
        entries.append(
            {'id': 4, 'cents': -200000, 'cat': '其他', 'note': 'B 转 A', 'ts': now_ms - 2000,
             'member': 'B', 'kind': 'transfer', 'toMember': 'A'})
    # 新的在前
    entries.sort(key=lambda e: (-e['ts'], -e['id']))
    return {
        'version': 1,
        'categories': ['其他', '餐饮', '交通', '工资'],
        'members': [{'id': 'A', 'name': 'A'}, {'id': 'B', 'name': 'B'}],
        'entries': entries,
        'accounts': [],
        'nextId': len(entries) + 1,
        'privacyAgreed': True,
    }


def main() -> int:
    if len(sys.argv) < 3:
        print('usage: make_test_book.py <in.json> <out.json> [1|2|3]')
        return 2
    src, dst = sys.argv[1], sys.argv[2]
    stage = int(sys.argv[3]) if len(sys.argv) > 3 else 3
    with open(src, 'r', encoding='utf-8') as f:
        data = json.load(f)
    books = [b for b in data.get('books', []) if b.get('id') != BOOK_ID]
    books.append({'id': BOOK_ID, 'name': BOOK_NAME, 'data': build(int(time.time() * 1000), stage)})
    data['books'] = books
    data['currentId'] = BOOK_ID
    with open(dst, 'w', encoding='utf-8') as f:
        json.dump(data, f, ensure_ascii=False)
    print('ok stage=%d books=%d current=%s' % (stage, len(books), BOOK_ID))
    return 0


if __name__ == '__main__':
    sys.exit(main())
