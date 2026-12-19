#!/usr/bin/env python3
"""Manage an independently registered Clash Party override through its local MCP."""
import base64, fcntl, json, os, re, sys, tempfile, urllib.request
from pathlib import Path
import yaml

OID='emacs-browser-sites-v1'
PREFIX='// emacs-browser-sites-v1:'
ROOT=Path.home()/'Library/Application Support/mihomo-party'

def request(method, args):
    cfg=yaml.safe_load((ROOT/'config.yaml').read_text())
    if not cfg.get('mcpEnabled'): raise RuntimeError('Clash Party MCP 未启用')
    payload={'jsonrpc':'2.0','id':1,'method':'tools/call','params':{'name':'call','arguments':{'method':method,'args':args}}}
    req=urllib.request.Request('http://127.0.0.1:%d/mcp'%int(cfg.get('mcpPort',28765)), data=json.dumps(payload,ensure_ascii=False).encode(), headers={'Content-Type':'application/json','Accept':'application/json, text/event-stream','Authorization':'Bearer '+str(cfg.get('mcpToken',''))})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req,timeout=35) as res: raw=res.read().decode()
    if raw.startswith(('event:','data:')): raw='\n'.join(x[5:].strip() for x in raw.splitlines() if x.startswith('data:'))
    doc=json.loads(raw)
    if doc.get('error') or doc.get('result',{}).get('isError'): raise RuntimeError('Clash Party 操作失败：'+method)
    return doc.get('result',{}).get('structuredContent',{}).get('result')

def validate(host,target):
    host=host.lower().rstrip('.')
    if len(host)>253 or len(host.split('.'))<2 or not all(re.fullmatch(r'[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?',x) for x in host.split('.')): raise ValueError('仅支持有效的普通域名')
    if not isinstance(target,str) or not target or re.search(r'[,\x00-\x1f]',target): raise ValueError('无效出站目标')
    return host

def ordered(rules):
    """精确域名先于后缀，同类规则更具体的域名优先。"""
    return sorted(rules.items(),key=lambda item:(0 if item[1]['type']=='DOMAIN' else 1,-len(item[0]),item[0]))

def encode(rules):
    payload=base64.b64encode(json.dumps(rules,ensure_ascii=False,sort_keys=True).encode()).decode()
    data=json.dumps([f"{v['type']},{h},{v['target']}" for h,v in ordered(rules)],ensure_ascii=False)
    return PREFIX+payload+'\nfunction main(config) {\n  const rules = '+data+';\n  const names = new Set(["DIRECT", ...(config["proxy-groups"] || []).map(x=>x.name), ...(config.proxies || []).map(x=>x.name)]);\n  for (const rule of rules) if (!names.has(rule.slice(rule.lastIndexOf(",")+1))) throw new Error("Emacs rule target missing");\n  if (!Array.isArray(config.rules)) throw new Error("Emacs rules require existing rules");\n  config.rules = rules.concat(config.rules);\n  return config;\n}\n'

def decode(script):
    if not isinstance(script,str) or not script.startswith(PREFIX): raise RuntimeError('覆写文件不属于 Emacs 管理，拒绝覆盖')
    value=json.loads(base64.b64decode(script.splitlines()[0][len(PREFIX):],validate=True))
    if not isinstance(value,dict): raise RuntimeError('规则数据无效')
    for h,v in list(value.items()):
        if isinstance(v,str): v={'type':'DOMAIN','target':v};value[h]=v
        if not isinstance(v,dict) or v.get('type') not in ('DOMAIN','DOMAIN-SUFFIX'): raise RuntimeError('规则类型无效')
        validate(h,v.get('target'))
    return value

def rules_in_kernel():
    x=request('mihomoRules',[])
    return x.get('rules',[]) if isinstance(x,dict) else []

def verify(rules):
    actual=rules_in_kernel()
    for i,(host,entry) in enumerate(ordered(rules)):
        target=entry['target'];kind='DomainSuffix' if entry['type']=='DOMAIN-SUFFIX' else 'Domain'
        if i>=len(actual): return False
        v=actual[i]
        if v.get('type')!=kind or str(v.get('payload','')).lower()!=host or v.get('proxy')!=target: return False
    return True

def apply(host,target,remove=False,kind='DOMAIN',reset=False):
    if not reset: host=validate(host, "DIRECT" if remove else target)
    if kind not in ('DOMAIN','DOMAIN-SUFFIX'): raise ValueError('规则类型无效')
    cfg=request('getOverrideConfig',[])
    items=cfg.get('items',[]) if isinstance(cfg,dict) else []
    current=next((x for x in items if x.get('id')==OID),None)
    if current and (current.get('type')!='local' or current.get('ext')!='js' or current.get('global') is not True): raise RuntimeError('现有覆写与预期不符')
    old=request('getOverride',[OID,'js']) if current else encode({})
    rules=decode(old)
    old_rules=dict(rules)
    if not remove and not reset and target!='DIRECT':
        proxies=request('mihomoProxies',[])
        entries=(proxies or {}).get('proxies',{})
        if target not in entries or entries[target].get('type') != 'Selector': raise RuntimeError('节点组已不存在，请刷新')
        leaf=target;seen=set()
        while leaf in entries and entries[leaf].get('now'):
            if leaf in seen: raise RuntimeError('节点组存在循环')
            seen.add(leaf);leaf=entries[leaf]['now']
        if leaf in ('DIRECT','REJECT','REJECT-DROP') or (leaf in entries and entries[leaf].get('type') in ('Direct','Reject')):
            raise RuntimeError('所选节点组当前指向直连或拦截，请先选择代理节点')
        if leaf not in entries or not entries[leaf].get('type') or entries[leaf].get('type') in ('Selector','URLTest','Fallback','LoadBalance'): raise RuntimeError('无法确认节点组的当前出口')
    if reset: rules={}
    elif remove: rules.pop(host,None)
    else: rules[host]={'type':kind,'target':target}
    new=encode(rules)
    before=request('getCurrentProfileItem',[]); profile=(before or {}).get('id')
    if not profile: raise RuntimeError('无法确认当前订阅')
    baseline=[(r.get('type'),r.get('payload'),r.get('proxy')) for r in rules_in_kernel()]
    old_prefix=[('DomainSuffix' if v['type']=='DOMAIN-SUFFIX' else 'Domain',h,v['target']) for h,v in ordered(old_rules)]
    if baseline[:len(old_prefix)] != old_prefix: raise RuntimeError('运行规则与已保存的自定义规则不一致，请先检查配置')
    expected=[('DomainSuffix' if v['type']=='DOMAIN-SUFFIX' else 'Domain',h,v['target']) for h,v in ordered(rules)]+baseline[len(old_prefix):]
    changed=False
    try:
        if current:
            if request('getOverride',[OID,'js'])!=old: raise RuntimeError('覆写已变更，请重试')
            changed=True; request('setOverride',[OID,'js',new])
        else:
            changed=True; request('addOverrideItem',[{'id':OID,'name':'Emacs 网站分流','type':'local','ext':'js','global':True,'file':new}])
        request('mihomoHotReloadConfig',[])
        actual=[(r.get('type'),r.get('payload'),r.get('proxy')) for r in rules_in_kernel()]
        if (request('getCurrentProfileItem',[]) or {}).get('id')!=profile or actual != expected: raise RuntimeError('规则未按预期生效')
    except Exception as e:
        if changed:
            try:
                if request('getOverride',[OID,'js'])!=new: raise RuntimeError('覆写发生并发修改')
                request('setOverride',[OID,'js',old]); request('mihomoHotReloadConfig',[])
                restored=[(r.get('type'),r.get('payload'),r.get('proxy')) for r in rules_in_kernel()]
                if restored != baseline: raise RuntimeError('恢复后规则未确认')
            except Exception: raise RuntimeError('应用失败且回滚未确认，请检查 Clash Party 覆写') from e
        raise RuntimeError('应用失败，已恢复先前覆写' if changed else '应用失败，未更改覆写') from e
    return {'host':host,'target':target,'message':'规则已应用并验证'}

def main():
    data=json.load(sys.stdin)
    if data.get('action') not in ('apply','remove','reset','list'): raise ValueError('不支持的操作')
    lock=Path(tempfile.gettempdir())/('emacs-clash-rule-%s.lock'%os.getuid())
    fd=os.open(str(lock),os.O_CREAT|os.O_RDWR|getattr(os,'O_NOFOLLOW',0),0o600)
    with os.fdopen(fd,'r+') as f:
        fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
        action=data.get('action')
        if action=='list':
            cfg=request('getOverrideConfig',[])
            item=next((x for x in (cfg or {}).get('items',[]) if x.get('id')==OID),None)
            return {'rules':decode(request('getOverride',[OID,'js'])) if item else {}}
        return apply(data.get('host',''),data.get('target','DIRECT'),action=='remove',data.get('kind','DOMAIN'),action=='reset')
if __name__=='__main__':
    try: print(json.dumps({'ok':True,'result':main()},ensure_ascii=False))
    except Exception as e: print(json.dumps({'ok':False,'error':str(e)},ensure_ascii=False));sys.exit(1)
