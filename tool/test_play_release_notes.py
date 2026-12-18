import unittest
from play_release_notes import INITIAL_UPLOAD, UPLOAD_STEP, published_base, summarize, reviewed_subjects, range_subjects


class NotesTests(unittest.TestCase):
    def test_reviewed_translation_exact_commit_and_subject(self):
        sha = 'a' * 40
        entry = {sha: {'subject': 'Fix VPN', 'ko': 'VPN 연결 수정'}}
        self.assertEqual(reviewed_subjects([(sha, 'Fix VPN')], entry), ['VPN 연결 수정'])
        for commits in [[('b' * 40, 'Fix VPN')], [(sha, 'Different change')]]:
            with self.assertRaises(RuntimeError):
                reviewed_subjects(commits, entry)

    def test_missing_or_invalid_translation_fails_closed(self):
        sha = 'a' * 40
        for entry in [None, {}, {'subject': 'Fix', 'ko': 'English'},
                      {'subject': 'Fix', 'ko': '수정\n다른 줄'}]:
            with self.assertRaises(RuntimeError):
                reviewed_subjects([(sha, 'Fix')], {sha: entry})

    def test_korean_subject_preserved_and_no_changes_empty(self):
        self.assertEqual(reviewed_subjects([('a' * 40, '연결 수정')], {}), ['연결 수정'])
        self.assertEqual(reviewed_subjects([], {}), [])

    def test_range_review_requires_exact_baseline_and_all_app_commits(self):
        commits = [('a' * 40, '중간 변경')]
        review = {'base': 'b' * 40, 'app_commits': ['a' * 40], 'summaries': ['최종 변경']}
        self.assertEqual(range_subjects('b' * 40, commits, ['중간 변경'], review), ['최종 변경'])
        self.assertEqual(range_subjects('c' * 40, commits, ['중간 변경'], review), ['중간 변경'])
        self.assertEqual(range_subjects('b' * 40, commits + [('d' * 40, '추가')], ['추가'], review), ['추가'])
        with self.assertRaises(RuntimeError):
            range_subjects('b' * 40, commits, [], dict(review, summaries=[]))

    def test_committed_review_files_are_valid_and_bounded(self):
        import json
        from pathlib import Path
        root = Path(__file__).parent
        entries = json.loads((root / 'play_release_summaries.json').read_text())
        commits = [(sha, entry['subject']) for sha, entry in entries.items()]
        self.assertEqual(len(reviewed_subjects(commits, entries)), 4)
        review = json.loads((root / 'play_release_range_review.json').read_text())
        selected = range_subjects(review['base'], [(sha, '') for sha in review['app_commits']], [], review)
        self.assertLessEqual(len(summarize(selected)), 500)
        self.assertNotIn('그 외 변경사항', summarize(selected))

    def test_no_app_changes(self):
        self.assertIn('앱 기능 변경 없이', summarize([]))

    def test_dedup_korean_subjects(self):
        self.assertEqual(summarize(['차량 표시 개선 (#12)', '차량 표시 개선', '연결 오류 수정']).count('차량 표시 개선'), 1)

    def test_unicode_limit(self):
        result = summarize(['가' * 600 + str(i) for i in range(20)])
        self.assertLessEqual(len(result), 500)
        self.assertIn('그 외 변경사항', result)

    def test_build_only_not_baseline(self):
        def get(path):
            if '/jobs?' in path:
                return {'jobs': [{'steps': [{'name': UPLOAD_STEP, 'conclusion': 'skipped'}]}]}
            return {'workflow_runs': [{'id': 1, 'run_number': 1, 'head_sha': 'a'*40}]}
        self.assertEqual(published_base('owner/repo', 2, get), INITIAL_UPLOAD)

    def test_upload_success_before_cleanup_failure(self):
        def get(path):
            if '/jobs?' in path:
                return {'jobs': [{'steps': [{'name': UPLOAD_STEP, 'conclusion': 'success'}]}]}
            return {'workflow_runs': [{'id': 1, 'run_number': 1, 'head_sha': 'a'*40, 'conclusion': 'failure'}]}
        self.assertEqual(published_base('owner/repo', 2, get), 'a'*40)

    def test_previous_attempt_success(self):
        def get(path):
            if '/jobs?' in path:
                conclusion = 'success' if '/attempts/1/' in path else 'failure'
                return {'jobs': [{'steps': [{'name': UPLOAD_STEP, 'conclusion': conclusion}]}]}
            return {'workflow_runs': [{'id': 1, 'run_number': 1, 'run_attempt': 2, 'head_sha': 'b'*40}]}
        self.assertEqual(published_base('owner/repo', 2, get), 'b'*40)

    def test_api_failure_not_empty_history(self):
        def get(path):
            raise RuntimeError('API denied')
        with self.assertRaises(RuntimeError):
            published_base('owner/repo', 2, get)

    def test_current_run_excluded(self):
        def get(path):
            self.assertNotIn('/jobs?', path)
            return {'workflow_runs': [{'id': 3, 'run_number': 3, 'head_sha': 'c'*40}]}
        self.assertEqual(published_base('owner/repo', 3, get), INITIAL_UPLOAD)

    def test_lookup_limit_fails_closed(self):
        def get(path):
            return {'workflow_runs': [{'id': 3, 'run_number': 3}] * 100}
        with self.assertRaises(RuntimeError):
            published_base('owner/repo', 3, get)


if __name__ == '__main__':
    unittest.main()
