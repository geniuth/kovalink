#!/usr/bin/env python3
"""Generate bounded Korean Play notes from changes since the last actual upload."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import unicodedata

INITIAL_UPLOAD = '39d9af2fc3416296a0da3e4af17ce9f525e4e8c5'
UPLOAD_STEP = 'Upload to internal testing only'
APP_PATHS = ('lib', 'assets', 'android', 'ios', 'third_party', 'pubspec.yaml', 'pubspec.lock')


def git(*args):
    return subprocess.check_output(['git', *args], text=True).strip()


def api(path):
    return json.loads(subprocess.check_output(['gh', 'api', path], text=True))


def published_base(repo, run_number, get=api):
    # Successful build-only runs must never advance the publication baseline.
    for page in range(1, 11):
        runs = get(f'repos/{repo}/actions/workflows/play-internal.yml/runs?branch=release&per_page=100&page={page}')['workflow_runs']
        for run in runs:
            if run['run_number'] >= run_number:
                continue
            for attempt in range(run.get('run_attempt', 1), 0, -1):
                response = get(f'repos/{repo}/actions/runs/{run["id"]}/attempts/{attempt}/jobs?per_page=100')
                if response.get('total_count', len(response['jobs'])) > 100:
                    raise RuntimeError('Too many jobs; cannot determine publication baseline')
                if any(step['name'] == UPLOAD_STEP and step['conclusion'] == 'success'
                       for job in response['jobs'] for step in job.get('steps', [])):
                    return run['head_sha']
        if len(runs) < 100:
            return INITIAL_UPLOAD
    raise RuntimeError('Publication history exceeds lookup bound; review baseline before publishing')


def summarize(subjects):
    lines = []
    for subject in subjects:
        # Commit/PR title is the reviewed human summary; never fabricate features.
        text = unicodedata.normalize('NFC', re.sub(r'\s+', ' ', subject).strip())
        text = re.sub(r'\s*\(#\d+\)$', '', text)
        if text and text not in lines:
            lines.append(text)
    if not lines:
        return '앱 기능 변경 없이 내부 테스트 배포 절차를 개선했습니다.\n'
    result = '이번 업데이트 변경사항\n'
    for i, line in enumerate(lines):
        line = line[:140] + ('…' if len(line) > 140 else '')
        addition = f'• {line}\n'
        if len(result + addition) > 470:
            result += f'• 그 외 변경사항 {len(lines) - i}건\n'
            break
        result += addition
    assert len(result) <= 500
    return result


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--base')
    p.add_argument('--output', default='build/play-notes')
    args = p.parse_args()
    head = os.environ.get('GITHUB_SHA', 'HEAD')
    base = args.base or published_base(os.environ['GITHUB_REPOSITORY'], int(os.environ['GITHUB_RUN_NUMBER']))
    if not re.fullmatch('[0-9a-f]{40}', base):
        raise ValueError('Invalid publication baseline SHA')
    subprocess.run(['git', 'merge-base', '--is-ancestor', base, head], check=True)
    # Exclude merge boilerplate; retain actual commits affecting shipped app inputs.
    subjects = git('log', '--reverse', '--no-merges', '--format=%s', f'{base}..{head}', '--', *APP_PATHS).splitlines()
    changed = git('diff', '--name-only', base, head, '--', *APP_PATHS)
    if changed and not subjects:
        raise RuntimeError('App changed only in merge resolution; add a reviewed Korean app commit summary')
    if any(not re.search('[가-힣]', subject) for subject in subjects):
        raise RuntimeError('App commits need reviewed Korean summaries; do not invent translations')
    notes = summarize(subjects)
    out = Path(args.output)
    out.mkdir(parents=True, exist_ok=True)
    (out / 'whatsnew-ko-KR').write_text(notes, encoding='utf-8')
    (out.parent / 'play-notes-provenance.json').write_text(json.dumps({'base': base, 'head': git('rev-parse', head), 'app_commit_subjects': subjects}, ensure_ascii=False, indent=2)+'\n')
    print(f'Play notes baseline: {base}\n{notes}')


if __name__ == '__main__':
    main()
