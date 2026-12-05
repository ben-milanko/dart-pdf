"""DartPDF 16.4 exact Microsoft Store draft projection. No network transport."""
from copy import deepcopy
from hashlib import sha256

PRODUCT='9N071VSV6RGK'
PUBLISHED='1152921505702600836'
DRAFT='1152921505702603199'
FILE='dartpdf-windows-store.msix'
PACKAGE_SHA='fa3c3553136fdd48b6839f943f62a68bb2570eb6b306a798eb610d7900b17f74'
BEFORE_SHA='5e88ac2718de294e5795a561d416cee8ef43d8a0c5b065c09637e2502b3d946d'
AFTER_SHA='cf5ec4bd4f109975256a31a86e3128fd7decdd4d72c477c3a24857f1864fb5bb'

class Refused(ValueError): pass

WRITABLE=frozenset("""applicationCategory pricing visibility targetPublishMode targetPublishDate listings
 hardwarePreferences automaticBackupEnabled canInstallOnRemovableMedia isGameDvrEnabled
 gamingOptions hasExternalInAppProducts meetAccessibilityGuidelines notesForCertification
 applicationPackages packageDeliveryOptions enterpriseLicensing allowMicrosoftDecideAppAvailabilityToFutureDeviceFamilies
 allowTargetFutureDeviceFamilies friendlyName trailers""".split())
RECEIPT=frozenset(('id','status','statusDetails','fileUploadUrl','lastModifiedDate','submissionId'))
PACKAGE_WRITE=frozenset(('fileName','fileStatus','minimumDirectXVersion','minimumSystemRam'))
PACKAGE_RECEIPT=frozenset(('id','version','architecture','languages','capabilities','targetDeviceFamilies','contentType','contentSize'))

def require(value, reason):
    if not value: raise Refused(reason)

def normal(x):
    require(isinstance(x,str),'missing English release notes')
    return x.replace('\r\n','\n').replace('\r','\n').strip()

def note_hash(x): return sha256(normal(x).encode()).hexdigest()

def listing(s):
    try: return s['listings']['en-us']['baseListing']
    except (KeyError,TypeError): raise Refused('missing exact English listing') from None

def normalized_pricing(pricing):
    require(isinstance(pricing, dict) and pricing.get('priceId')=='Free',
            'unexpected or missing free pricing')
    ignored={'isAdvancedPricingModel','sales'}
    require(set(pricing)<=ignored|{'priceId','marketSpecificPricings','trialPeriod'},
            'unknown pricing field')
    require('isAdvancedPricingModel' not in pricing or
            isinstance(pricing['isAdvancedPricingModel'],bool),
            'unexpected advanced-pricing flag')
    # Microsoft documents isAdvancedPricingModel as read-only and deprecated
    # pricing.sales as ignored by PUT. Never infer absence or modify a sale.
    require(not pricing.get('sales'), 'unexpected nonempty legacy sales')
    market=pricing.get('marketSpecificPricings')
    require(isinstance(market,dict) and len(market)==2 and
            all(isinstance(k,str) and isinstance(v,str) for k,v in market.items()),
            'unexpected market pricing shape or count')
    require(isinstance(pricing.get('trialPeriod'),str),'missing trial setting')
    return {k: deep_copy for k,deep_copy in deepcopy(pricing).items() if k not in ignored}

def state(s):
    require(isinstance(s,dict),'missing submission')
    require(not s.get('sales'),'sales data must not be changed by this operation')
    body={k:v for k,v in s.items() if k not in RECEIPT and k!='sales'}
    require(not set(body)-WRITABLE,'unknown provider field, refusing lossy PUT')
    require({'pricing','visibility','targetPublishMode','listings','applicationPackages','packageDeliveryOptions'}<=body.keys(),'missing real provider settings')
    body['pricing']=normalized_pricing(body['pricing'])
    require(isinstance(body['allowMicrosoftDecideAppAvailabilityToFutureDeviceFamilies'],bool),'missing default device policy')
    f=body.get('allowTargetFutureDeviceFamilies')
    require(isinstance(f,dict) and f and all(isinstance(k,str) and isinstance(v,bool) for k,v in f.items()),'invalid device family permissions')
    packages=body['applicationPackages']
    require(isinstance(packages,list),'missing provider package inventory')
    for p in packages:
        require(isinstance(p,dict) and PACKAGE_WRITE<=p.keys() and not set(p)-PACKAGE_WRITE-PACKAGE_RECEIPT,'unknown package field or missing write field')
    return body

def ids(app):
    require(app.get('id')==PRODUCT,'unexpected Microsoft product')
    require((app.get('lastPublishedApplicationSubmission') or {}).get('id')==PUBLISHED,'public submission changed')
    require((app.get('pendingApplicationSubmission') or {}).get('id')==DRAFT,'pending submission changed')

def prepare(app,live,draft,new_notes,*,package_sha,phase=lambda _name: None):
    phase("submission-identity")
    ids(app)
    require(package_sha==PACKAGE_SHA,'artifact does not match verified Windows release package')
    require(live.get('id')==PUBLISHED and live.get('status')=='Published','live receipt differs')
    require(draft.get('id')==DRAFT and draft.get('status')=='PendingCommit','draft cannot be changed')
    phase("provider-schema")
    x,y=state(live),state(draft)
    phase("package-replacement")
    xp,yp=x['applicationPackages'],y['applicationPackages']
    require(len(xp)==1 and len(yp)==2,'same known Windows package replacement required')
    old=xp[0]
    require((old.get('fileName'),old.get('fileStatus'),old.get('version'),old.get('architecture'))==(FILE,'Uploaded','16.3.0.0','x64'),'unexpected live package')
    deleting=[p for p in yp if p.get('fileStatus')=='PendingDelete']
    uploading=[p for p in yp if p.get('fileStatus')=='PendingUpload']
    require(len(deleting)==len(uploading)==1,'replacement package state changed')
    require({**deleting[0],'fileStatus':'Uploaded'}==old,'draft does not preserve the intended old-package removal')
    fresh=uploading[0]
    require(fresh.get('fileName')==FILE and fresh.get('version') in (None,'16.4.0.0') and fresh.get('architecture') in (None,'x64'),'unexpected draft package')
    phase("note-provenance")
    require(note_hash(listing(x).get('releaseNotes'))==BEFORE_SHA,'previous public notes do not match expected 16.3')
    require(note_hash(new_notes)==AFTER_SHA,'new notes do not match frozen 16.4')
    prior=note_hash(listing(y).get('releaseNotes'))
    require(prior in (BEFORE_SHA,AFTER_SHA),'draft notes changed independently')
    phase("settings-parity")
    carry=['pricing','visibility','targetPublishMode','targetPublishDate','packageDeliveryOptions','enterpriseLicensing','allowTargetFutureDeviceFamilies','allowMicrosoftDecideAppAvailabilityToFutureDeviceFamilies','trailers']
    require(all(x.get(k)==y.get(k) for k in carry),'draft pricing, release or settings differ from the known public baseline')
    phase("listing-parity")
    old_listings=deepcopy(x['listings']); draft_listings=deepcopy(y['listings'])
    old_listings['en-us']['baseListing'].pop('releaseNotes')
    draft_listings['en-us']['baseListing'].pop('releaseNotes')
    require(old_listings==draft_listings,'draft had other listing changes')
    phase("notes-projection")
    expected=deepcopy(y)
    if prior==AFTER_SHA: return None,expected
    listing(expected)['releaseNotes']=normal(new_notes)
    body=deepcopy(expected)
    body['applicationPackages']=[{k:p[k] for k in PACKAGE_WRITE} for p in yp]
    undo=deepcopy(expected); listing(undo)['releaseNotes']=listing(y)['releaseNotes']
    require(undo==y,'projection changed something beyond exact English notes')
    return body,expected

def verify(app,draft,expected):
    ids(app)
    require(draft.get('id')==DRAFT and draft.get('status')=='PendingCommit','saved draft state differs')
    got=deepcopy(state(draft))
    require(note_hash(listing(got).get('releaseNotes'))==AFTER_SHA,'saved notes do not match the exact source')
    listing(got)['releaseNotes']=listing(expected)['releaseNotes']
    require(got==expected,'saved state differs beyond the authorised notes')
