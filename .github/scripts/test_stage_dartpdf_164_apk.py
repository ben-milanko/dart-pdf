import unittest
from unittest.mock import patch
import stage_dartpdf_164_apk as stage

class TestExactSignature(unittest.TestCase):
    def report(self, signer=stage.SIGNER, dn='CN=DartPDF', v3='true', extra=''):
        return (f'Signer #1 certificate SHA-256 digest: {signer}\nSigner #1 certificate DN: {dn}\n'
                'Verified using v2 scheme (APK Signature Scheme v2): true\n'
                f'Verified using v3 scheme (APK Signature Scheme v3): {v3}\n{extra}').encode()

    def test_only_production_single_signer_with_both_schemes(self):
        stage.validate_signed(self.report())
        for bad in (self.report(signer='a'*64), self.report(dn='Android Debug'),
                    self.report(v3='false'), self.report(extra='Signer #2 certificate SHA-256 digest: '+'b'*64+'\n')):
            with self.assertRaises(ValueError):
                stage.validate_signed(bad)

    def test_refuses_other_repo_branch_and_trigger(self):
        good = {'GITHUB_REPOSITORY':'ben-milanko/dart-pdf','GITHUB_REPOSITORY_ID':'1264447327',
                'GITHUB_REF':'refs/heads/main','GITHUB_EVENT_NAME':'workflow_dispatch'}
        with patch.dict(stage.os.environ, good, clear=True):
            stage.check_run()
        for key in good:
            with patch.dict(stage.os.environ, {**good,key:'ineligible'}, clear=True):
                with self.assertRaises(ValueError):
                    stage.check_run()
