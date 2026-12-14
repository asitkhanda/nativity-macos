#!/usr/bin/env python3
"""Fails if a release build could read a launch flag or include a debug-only tool.

1. Every `CommandLine.arguments` read under Sources/ must sit inside `#if DEBUG`, so a notarized build cannot be steered by launch arguments.
2. Every Swift file in Sources/Debug/ must be wrapped in `#if DEBUG` from its first line to its last.
"""
import glob, sys

problems = []
for path in sorted(glob.glob('Sources/**/*.swift', recursive=True)):
    stack = []  # one entry per open #if: True when that level is debug-only
    lines = open(path, encoding='utf-8').read().split('\n')
    for number, line in enumerate(lines, 1):
        text = line.strip()
        if text.startswith('#if'):
            stack.append(text == '#if DEBUG')
        elif text.startswith('#else') or text.startswith('#elseif'):
            if stack:
                stack[-1] = False
        elif text.startswith('#endif'):
            if stack:
                stack.pop()
        elif 'CommandLine.arguments' in line and not any(stack):
            problems.append(f'{path}:{number}: launch flag read outside #if DEBUG')

for path in sorted(glob.glob('Sources/Debug/*.swift')):
    lines = [l for l in open(path, encoding='utf-8').read().split('\n') if l.strip()]
    if not lines or lines[0].strip() != '#if DEBUG' or lines[-1].strip() != '#endif':
        problems.append(f'{path}: debug-only file is not wrapped in #if DEBUG')

if problems:
    print('\n'.join(problems))
    sys.exit(1)
print('Debug isolation OK')
