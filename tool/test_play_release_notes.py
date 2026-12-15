import unittest
from play_release_notes import INITIAL_UPLOAD, UPLOAD_STEP, published_base, summarize


class NotesTests(unittest.TestCase):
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
