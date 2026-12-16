from copy import deepcopy
from pathlib import Path
import unittest
import notes164_plan as g
import stage_notes164 as service
P=Path(__file__).resolve().parents[2] / "release-notes"

class DraftTests(unittest.TestCase):
 def setUp(self):
    self.new=(P/'16.4.0-stores.txt').read_text()
    old=(P/'16.3.0-stores.txt').read_text().strip()
    package={'fileName':g.FILE,'fileStatus':'Uploaded','version':'16.3.0.0','architecture':'x64','id':'old-package','minimumDirectXVersion':'None','minimumSystemRam':'None'}
    listing={'en-us':{'baseListing':{'releaseNotes':old,'images':[{'fileName':'first.png'},{'fileName':'second.png'}]}},'fr-fr':{'baseListing':{'releaseNotes':'Ne pas modifier'}}}
    self.live=dict(id=g.PUBLISHED,status='Published',pricing={'priceId':'Free','marketSpecificPricings':{'AU':'Free','US':'Free'},'trialPeriod':'NoFreeTrial','isAdvancedPricingModel':False,'sales':[]},visibility='Public',targetPublishMode='Immediate',listings=listing,applicationPackages=[package],packageDeliveryOptions={'isMandatoryUpdate':False},allowMicrosoftDecideAppAvailabilityToFutureDeviceFamilies=False,allowTargetFutureDeviceFamilies={'Desktop':True,'Xbox':False})
    self.draft=deepcopy(self.live); self.draft.update(id=g.DRAFT,status='PendingCommit',fileUploadUrl='secret-redacted-fixture')
    self.draft['pricing']['isAdvancedPricingModel']=True
    deleted=self.draft['applicationPackages'][0];deleted['fileStatus']='PendingDelete'
    self.draft['applicationPackages'].append({k:v for k,v in {**deleted,'fileStatus':'PendingUpload'}.items() if k in g.PACKAGE_WRITE})
    self.app=dict(id=g.PRODUCT,lastPublishedApplicationSubmission={'id':g.PUBLISHED},pendingApplicationSubmission={'id':g.DRAFT})
 def prepare(self,**extra):
    return g.prepare(self.app,self.live,self.draft,self.new,**({'package_sha':g.PACKAGE_SHA}|extra))
 def test_only_english_notes_keep_every_field(self):
    wire,expected=self.prepare()
    check=deepcopy(expected);g.listing(check)['releaseNotes']=g.listing(self.draft)['releaseNotes']
    self.assertEqual(check,g.state(self.draft))
    self.assertNotIn('fileUploadUrl',wire)
    self.assertNotIn('isAdvancedPricingModel',wire['pricing'])
    self.assertNotIn('sales',wire['pricing'])
    self.assertEqual(wire['pricing']['marketSpecificPricings'],self.live['pricing']['marketSpecificPricings'])
    self.assertEqual(list(map(lambda z:z['fileStatus'],wire['applicationPackages'])),['PendingDelete','PendingUpload'])
    g.verify(self.app,dict(expected,id=g.DRAFT,status='PendingCommit'),expected)
 def test_idempotence(self):
    g.listing(self.draft)['releaseNotes']=self.new
    self.assertIsNone(self.prepare()[0])
 def test_read_only_cannot_send_any_write(self):
    def forbidden(*args):
        self.fail('read-only mode must not access writer or history')
    self.assertEqual(service.once(lambda:(self.app,self.live,self.draft),self.new,'inspect',
                                  forbidden,forbidden,forbidden,g.PACKAGE_SHA),
                     'exact_draft_eligible_for_notes_only_save')

 def test_guarded_save_uses_one_put_and_reopens_exact_draft(self):
    actions=[]
    def put(wire):
        actions.append('put')
        g.listing(self.draft)['releaseNotes']=g.listing(wire)['releaseNotes']
    r=service.once(lambda:(self.app,self.live,self.draft),self.new,'save',
                   lambda:True,put,lambda:actions.append('intent'),g.PACKAGE_SHA)
    self.assertEqual(actions,['intent','put'])
    self.assertEqual(r,'notes_saved_and_reopened_without_other_changes')

 def test_competing_state_and_prior_uncertain_write_refuse_before_put(self):
    def forbidden(*args):
        self.fail('write must not start on mismatched or uncertain state')
    with self.assertRaises(g.Refused):
        service.once(lambda:(self.app,self.live,self.draft),self.new,'save',
                     lambda:False,forbidden,forbidden,g.PACKAGE_SHA)
    calls=[]
    def before():
        calls.append('read')
        if len(calls)==2:
            self.draft['targetPublishMode']='Manual'
        return self.app,self.live,self.draft
    with self.assertRaises(g.Refused):
        service.once(before,self.new,'save',lambda:True,forbidden,forbidden,g.PACKAGE_SHA)
    self.assertEqual(calls,['read','read'])

 def test_wire_path_forbids_publish_and_other_products(self):
    for weird in (service.TARGET+'/commit', service.TARGET.replace(g.DRAFT,g.PUBLISHED),
                  'https://elsewhere.invalid/'):
        with self.assertRaises(g.Refused):
            service.request_put(weird,'not-a-token',{})

 def test_no_unknown_or_competing_submissions(self):
    self.app['pendingApplicationSubmission']['id']='000'
    with self.assertRaises(g.Refused): self.prepare()
 def test_unverified_sas_or_sales_or_digest_cannot_write(self):
    self.draft['pricing']['sales']=[{'name':'unexpected'}]
    with self.assertRaises(g.Refused): self.prepare()
    self.draft['pricing']['sales']=[]
    with self.assertRaises(g.Refused): self.prepare(package_sha='0'*64)
 def test_package_identity_carry(self):
    self.draft['applicationPackages'][1]['fileName']='other.msix'
    with self.assertRaises(g.Refused): self.prepare()
 def test_pricing_and_images_do_not_change(self):
    self.draft['pricing']['marketSpecificPricings']['AU']='Tier2'
    with self.assertRaises(g.Refused): self.prepare()
    self.draft=deepcopy(self.live);g.listing(self.draft)['images'].reverse()
    with self.assertRaises(g.Refused): self.prepare()
 def test_unknown_provider_field_refused(self):
    self.draft['unexpectedField']=None
    with self.assertRaises(g.Refused): self.prepare()
 def test_saved_delta_checks_non_english_locale(self):
    _,exact=self.prepare(); actual=dict(deepcopy(exact),id=g.DRAFT,status='PendingCommit')
    actual['listings']['fr-fr']['baseListing']['releaseNotes']='Changed'
    with self.assertRaises(g.Refused): g.verify(self.app,actual,exact)


class SchemaShapeTest(unittest.TestCase):
    def test_schema_shape_does_not_emit_unknown_field_names_or_values(self):
        payload = {"unverified-private-key": "private-root-value",
                   "pricing": {"trialPeriod": "private-trial-value"},
                   "applicationPackages": [{"fileName": "private-file-value",
                                            "unverified-package-key": "private-package-value"}]}
        result = service.schema_shape(payload)
        self.assertEqual(result["root"]["unrecognized"], 1)
        self.assertEqual(result["packages"][0]["unrecognized"], 1)
        self.assertIn("trialPeriod", result["pricing"]["known"])
        self.assertNotIn("private", str(result))
        self.assertNotIn("unverified", str(result))
