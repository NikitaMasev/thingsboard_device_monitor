// ThingsBoard latest-values widget. All state belongs to this widget instance.
self.typeParameters = () => ({ maxDatasources: 1, hasDataPageLink: false });
const minute = 60000, day = 1440 * minute;
let root, clock, renderTimer, lang = 'en', devices = [], selection = [], filter = 'all';
let query = '', network = '', page = 1, history, editing = false, writing = false;
const requests = new Set();
const t = (en, ru) => lang === 'ru' ? ru : en;
const escapeText = value => String(value ?? '—').replace(/[&<>"']/g, c =>
  ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[c]));
const find = selector => root.querySelector(selector);
const period = seconds => Number.isInteger(+seconds) && +seconds >= 5 && +seconds <= 86400
  ? +seconds : 60;
const number = v => v != null && v !== '' && Number.isFinite(+v);
const time = (ts, short = false) => ts ? new Date(+ts).toLocaleTimeString(
  t('en-GB', 'ru-RU'), {hour:'2-digit', minute:'2-digit', second:short ? undefined : '2-digit'}
) : '—';
const date = ts => ts ? new Date(+ts).toLocaleDateString(t('en-GB','ru-RU')) : '—';
const sec = () => t('s', 'с');
const ms = () => t('ms', 'мс');
function ago(ts) {
  if (!ts) return t('No heartbeat', 'Нет пингов');
  const elapsed = Math.max(0, Math.floor((Date.now() - ts) / 1000));
  if (elapsed < 60) return elapsed + ' ' + sec();
  if (elapsed < 3600) return Math.floor(elapsed / 60) + t(' min', ' мин');
  if (elapsed < 86400) return Math.floor(elapsed / 3600) + t(' h', ' ч');
  return Math.floor(elapsed / 86400) + t(' d', ' дн.');
}
function label(status) {
  const values = {
    OK: t('Reachable','Доступен'), DISABLED: t('Disabled','Выкл.'),
    TLS_ERROR: t('TLS error','Ошибка TLS'), DNS_ERROR: t('DNS error','Ошибка DNS'),
    NETWORK_ERROR: t('Network error','Ошибка сети'), TIMEOUT: t('Timeout','Таймаут'),
    HTTP_ERROR: t('HTTP error','Ошибка HTTP'), REDIRECT: t('Redirect','Редирект'),
    UNEXPECTED_RESPONSE: t('Unexpected reply','Другой ответ'),
    ADDRESS_BLOCKED: t('Filtered IP','IP отфильтрован')
  };
  return Object.prototype.hasOwnProperty.call(values,status) ? values[status] : '—';
}
function failed(status) {
  return !!status && status !== 'OK' && status !== 'DISABLED';
}
function backend(status, code) {
  return ['HTTP_ERROR','REDIRECT'].includes(status) && /^[1-5][0-9]{2}$/.test(String(code)) ? 'OK' : status;
}
function annotate(d, now) {
  d.timeout = +d.inactivityTimeout > 0 ? +d.inactivityTimeout : 5 * minute;
  d.online = d.last > 0 && now - d.last < d.timeout;
  d.apiStatus = backend(d.apiStatus,d.apiHttpStatus);
  d.issue = d.online && (failed(d.apiStatus) || failed(d.internetStatus));
  return d;
}
function rows() {
  const data = new Map();
  for (const series of self.ctx.data || []) {
    const source = series.datasource;
    const id = source.entityId && (source.entityId.id || source.entityId);
    if (!id || !series.data.length) continue;
    if (!data.has(id)) data.set(id,{id,name:source.entityName || source.name || id,last:0});
    const d = data.get(id);
    const [ts,value] = series.data[series.data.length - 1];
    const key = series.dataKey.name;
    d[key] = value;
    if (key === 'heartbeat') d.last = +ts;
  }
  return [...data.values()].map(d => annotate(d,Date.now()))
    .sort((a,b) => a.name.localeCompare(b.name,undefined,{numeric:true}));
}
function pageSlice(list, requested) {
  const pages = Math.max(1, Math.ceil(list.length / 20));
  const index = Math.max(1,Math.min(pages,Math.trunc(+requested) || 1));
  return {pages,index,items:list.slice((index-1)*20,index*20)};
}
function matches(d) {
  const ok = filter === 'all' || (filter === 'online' && d.online) ||
    (filter === 'offline' && !d.online) || (filter === 'issue' && d.issue);
  return ok && (!network || d.networkType === network) &&
    [d.name,d.model,d.appVersion].join(' ').toLowerCase().includes(query.trim().toLowerCase());
}
const tag = d => '<span class="dm-tag '+(d.online?'good':'muted')+'">'+
  (d.online?t('Online','Онлайн'):t('Offline','Офлайн'))+'</span>';
function response(status, code, latency) {
  const parts = [];
  if (/^[1-5][0-9]{2}$/.test(String(code))) parts.push('HTTP '+Number(code));
  if (number(latency) && +latency >= 0) parts.push(Number(latency)+' '+ms());
  if (status!=='OK' || !parts.length) parts.unshift(label(status));
  return parts.join(' · ');
}
function probe(d,key,fresh) {
  const status=d[key+'Status'];
  if (!status || (fresh && !d.online)) return '—';
  const value = response(status,d[key+'HttpStatus'],d[key+'LatencyMs']);
  return '<span class="'+(failed(status)?'bad':status==='OK'?'good':'muted')+'">'+escapeText(value)+'</span>';
}
function toolbar(title,extra='') {
  return '<header><div><div class="dm-eyebrow">'+t('DEVICE MONITOR','МОНИТОРИНГ')+'</div><h1>'+
    escapeText(title)+'</h1></div><div class="dm-actions">'+extra+
    '<button data-action="lang" aria-label="Language">'+t('RU','EN')+'</button></div></header>';
}
const action = (name,title,cls='') => '<button class="'+cls+'" data-action="'+name+'">'+title+'</button>';
function overview() {
  const networks = Array.from(new Set(devices.map(d=>d.networkType).filter(Boolean))).sort();
  const top = toolbar(t('App installations','Установки приложений'),
    action('batch',t('Group settings','Настроить группу'),'primary'));
  root.innerHTML=top+'<div class="dm-stats"></div><section class="dm-panel dm-list">'+
    '<div class="dm-tools"><input type="search" placeholder="'+t('Search name, model or version','Имя, модель или версия')+'">'+
    '<select aria-label="Network"><option value="">'+t('All networks','Все сети')+'</option>'+
    networks.map(n=>'<option>'+escapeText(n)+'</option>').join('')+'</select></div>'+
    '<div class="dm-scroll"><div class="dm-grid dm-head">'+
    [t('Device','Устройство'),t('State','Статус'),t('Last ping','Пинг'),t('Network','Сеть'),
      t('App','Версия'),t('Backend','Бэкенд'),t('Internet','Интернет')].map(v=>'<span>'+v+'</span>').join('')+
    '</div><div class="dm-items"></div></div><footer></footer></section>';
  find('input').value=query;
  if (!networks.includes(network)) network='';
  find('select').value=network;
  find('input').oninput=e=>{query=e.target.value;page=1;drawList();};
  find('select').onchange=e=>{network=e.target.value;page=1;drawList();};
  drawList();
}
function drawList() {
  const on=devices.filter(d=>d.online).length;
  const counts=[
    ['all',t('All devices','Все устройства'),devices.length],
    ['online',t('Online','Онлайн'),on],
    ['offline',t('Offline','Офлайн'),devices.length-on],
    ['issue',t('Failed checks','Сбои проверок'),devices.filter(d=>d.issue).length]
  ];
  find('.dm-stats').innerHTML=counts.map(([id,text,count])=>
    '<button data-action="filter" data-id="'+id+'" class="'+id+(filter===id?' chosen':'')+'">'+
    '<span>'+text+'</span><b>'+count+'</b></button>').join('');
  selection=devices.filter(matches);
  const result=pageSlice(selection,page);
  page=result.index;
  find('[data-action=batch]').disabled=!selection.length;
  find('.dm-items').innerHTML=result.items.map(d=>
    '<button class="dm-grid dm-row" data-action="device" data-id="'+escapeText(d.id)+'">'+
    '<span><b>'+escapeText(d.name)+'</b><small>'+escapeText(d.model)+'</small></span>'+
    '<span>'+tag(d)+'</span><span title="'+date(d.last)+' '+time(d.last)+'">'+ago(d.last)+'</span>'+
    '<span>'+escapeText(d.networkType)+'</span><span>'+escapeText(d.appVersion)+'</span>'+
    '<span>'+probe(d,'api',true)+'</span><span>'+probe(d,'internet',true)+'</span></button>').join('') ||
    '<p class="dm-empty">'+(devices.length?t('No matches','Ничего не найдено'):
      t('No devices yet. Check the fleet alias and send a heartbeat.','Проверьте фильтр устройств и отправьте первый пинг.'))+'</p>';
  find('footer').innerHTML='<span>'+selection.length+t(' devices',' устройств')+'</span><div>'+
    action('prev','←')+' '+page+' / '+result.pages+' '+action('next','→')+'</div>';
  find('[data-action=prev]').disabled=page===1;
  find('[data-action=next]').disabled=page===result.pages;
}

// Heartbeat timestamps are stored by ThingsBoard. Interpret the last 24 h
// using the current period and combine adjacent slots for narrow displays.
function bins(times, now, step) {
  const end = Math.floor(now / step) * step;
  const start = end - Math.floor(day / step) * step;
  const values = Array((end-start)/step).fill(0);
  let known = false;
  for (const ts of times) {
    if (ts < start) known = true;
    if (ts >= start && ts < end) values[Math.floor((ts-start)/step)]++;
  }
  return values.map((count,i) => {
    if (count) known = true;
    return {start:start+i*step,count,known};
  });
}
function api(path, body) {
  return new Promise((resolve,reject) => {
    const reply = body===undefined ? self.ctx.http.get(path) : self.ctx.http.post(path,body);
    let sub;
    sub=reply.subscribe(result=>{requests.delete(sub);resolve(result);},
      error=>{requests.delete(sub);reject(error);});
    if (sub && !sub.closed) requests.add(sub);
  });
}
const endpoint = d => '/api/plugins/telemetry/DEVICE/'+encodeURIComponent(d.id);
const attr = (d,scope) => endpoint(d)+'/values/attributes/'+scope+'_SCOPE';
const series = (d,keys,from,to,limit) => api(endpoint(d)+'/values/timeseries?keys='+keys+
  '&agg=NONE&orderBy=DESC&limit='+limit+'&startTs='+from+'&endTs='+to);
async function readHistory(d, h) {
  if (h.loading || !root) return;
  h.loading=true;
  const upper=Date.now()+1;
  try {
    const left=Math.max(upper-day-86400000,h.until || upper-day-period(d.heartbeatIntervalSec)*1000);
    const all=new Set(h.times.filter(ts=>ts>=upper-2*day));
    let right=upper;
    while (right>left) {
      const data=await series(d,'heartbeat',left,right,1000);
      if (history!==h || !root) return;
      const batch=data.heartbeat || [];
      let oldest=right;
      for (const v of batch) { all.add(+v.ts); oldest=Math.min(oldest,+v.ts); }
      if (batch.length<1000) break;
      if (oldest<=left) break;
      if (oldest>=right) throw new Error('Invalid timestamp');
      right=oldest;
    }
    if (!h.until) {
      const before=await series(d,'heartbeat',0,left,1);
      h.prior=before.heartbeat?.[0]?.ts;
    }
    const names=['apiStatus','apiCheckedAt','apiLatencyMs','apiHttpStatus','networkType'];
    const chart=await series(d,names.join(','),upper-day,upper,600);
    const records=new Map();
    for (const key of names) {
      for (const v of chart[key] || []) {
        if (!records.has(v.ts)) records.set(v.ts,{ts:v.ts});
        records.get(v.ts)[key]=v.value;
      }
    }
    const samples=new Map();
    for (const v of records.values()) {
      if (!v.apiStatus || v.apiStatus==='DISABLED') continue;
      const ts=+v.apiCheckedAt || +v.ts;
      if (ts>=upper-day && !samples.has(ts)) samples.set(ts,{...v,ts});
    }
    h.samples=[...samples.values()].sort((a,b)=>a.ts-b.ts).slice(-30);
    h.times=[...all];
    h.until=upper;
    h.failed=false;
  } catch (_) {
    h.failed=true;
  } finally {
    h.loading=false;
    if (root && history===h && !editing) drawHistory(h);
  }
}
function drawHistory(h) {
  const panel=find('.dm-history');
  if (!panel) return;
  if (h.failed || !h.until) {
    panel.textContent=h.failed?t('History unavailable. Check read permissions.','История недоступна. Проверьте права на чтение.'):t('Loading history…','Загрузка истории…');
    return;
  }
  const slots=bins(h.prior?[...h.times,h.prior]:h.times,Date.now(),h.step);
  const grouping=Math.max(1,Math.ceil(slots.length/144));
  let strip='';
  for(let i=0;i<slots.length;i+=grouping) {
    const block=slots.slice(i,i+grouping);
    const seen=block.filter(v=>v.count>0).length;
    const known=block.filter(v=>v.known).length;
    const title=time(block[0].start,true)+' – '+time(block[block.length-1].start+h.step,true)+' · '+seen+'/'+known;
    strip+='<span title="'+title+'" class="'+(!known?'empty':!seen?'lost':seen<known?'partial':'full')+'"></span>';
  }
  const received=slots.filter(v=>v.count).length;
  const missed=slots.filter(v=>v.known&&!v.count).length;
  panel.innerHTML='<div class="dm-line"><h2>'+t('Heartbeats · 24 hours','Пинги · 24 часа')+
    '</h2><span>'+t('Current interval','Текущий интервал')+' · '+h.step/1000+' '+sec()+'</span></div>'+
    '<div class="dm-strip">'+strip+'</div><div class="dm-line"><span>'+time(slots[0].start,true)+
    '</span><div class="dm-legend"><i class="full"></i>'+t('Received','Получено')+' '+received+
    ' <i class="lost"></i>'+t('Missed','Пропущено')+' '+missed+' <i class="partial"></i>'+t('Partial','Частично')+
    ' <i class="empty"></i>'+t('Unknown','Нет истории')+'</div><span>'+time(slots[slots.length-1].start+h.step,true)+'</span></div>';
  const chart=find('.dm-chart');
  const samples=h.samples;
  if(!samples.length) {
    chart.innerHTML='<h2>'+t('Backend response time','Время ответа бэкенда')+'</h2>'+t('No recent checks','Нет свежих проверок');
    return;
  }
  const peak=Math.max(50,Math.ceil(Math.max(...samples.map(v=>+v.apiLatencyMs||0))/50)*50);
  const caption=v=>time(v.ts)+' · '+escapeText(v.networkType)+' · '+
    response(backend(v.apiStatus,v.apiHttpStatus),v.apiHttpStatus,v.apiLatencyMs);
  chart.innerHTML='<div class="dm-line"><h2>'+t('Backend response time','Время ответа бэкенда')+'</h2>'+
    '<div class="dm-legend"><i class="wifi"></i>Wi-Fi <i class="full"></i>'+t('Other','Другая сеть')+
    ' <i class="lost"></i>'+t('Failed','Сбой')+'</div></div><div class="dm-chart-body"><div>'+peak+' '+ms()+
    '</div><div class="dm-bars">'+samples.map((v,i)=>{
      const bad=failed(backend(v.apiStatus,v.apiHttpStatus));
      const height=bad?10:Math.max(3,Math.round((+v.apiLatencyMs || 0)/peak*100));
      return '<button data-sample="'+i+'" title="'+caption(v)+'" aria-label="'+caption(v)+'"><i class="'+
        (bad?'lost':v.networkType==='Wi-Fi'?'wifi':'full')+'" style="height:'+height+'%"></i></button>';
    }).join('')+'</div></div><div class="dm-line"><span>'+time(samples[0].ts,true)+'</span>'+
    '<span>'+time(samples[samples.length-1].ts,true)+'</span></div><div class="dm-caption"></div>';
  const describe=i=>{find('.dm-caption').innerHTML=caption(samples[i]);};
  chart.querySelectorAll('button').forEach((el,i)=>{el.onmouseenter=el.onfocus=el.onclick=()=>describe(i);});
  describe(samples.length-1);
}
function details(d) {
  if(!d){root.innerHTML=action('back',t('← All devices','← Все устройства'));return;}
  const rows=[
    [t('Model','Модель'),d.model],['Android',d.androidVersion],
    [t('App version','Версия'),d.appVersion],[t('Build','Сборка'),d.appBuild],
    [t('Network','Сеть'),d.networkType],['VPN',d.vpn==null?'—':String(d.vpn)==='true'?t('On','Вкл.'):t('Off','Выкл.')],
    [t('Battery','Заряд'),number(d.batteryPercent)?+d.batteryPercent+'%':'—'],
    [t('Offline after','Порог офлайна'),d.timeout/1000+' '+sec()]
  ];
  const check=(key,title)=>'<div class="dm-check"><div><b>'+title+'</b><small>'+time(d[key+'CheckedAt'])+
    '</small></div>'+probe(d,key,false)+'</div>';
  let extra='';
  try {
    const list=JSON.parse(d.internetResults);
    if (Array.isArray(list)) extra=list.slice(0,8).map(v=>'<div class="dm-endpoint">'+escapeText(v.url)+
      '<span>'+escapeText(response(v.status,v.httpStatus,v.latencyMs))+'</span></div>').join('');
  } catch (_) {}
  root.innerHTML=action('back',t('← All devices','← Все устройства'),'link')+
    toolbar(d.name,tag(d)+action('settings',t('Settings','Настройки'),'primary'))+
    '<div class="dm-pair"><section class="dm-panel"><h2>'+t('Device','Устройство')+'</h2><div class="dm-fields">'+
    rows.map(([k,v])=>'<div><small>'+k+'</small><b>'+escapeText(v)+'</b></div>').join('')+
    '</div></section><section class="dm-panel"><h2>'+t('Last heartbeat','Последний пинг')+'</h2><p>'+
    date(d.last)+' · '+time(d.last)+' · '+ago(d.last)+'</p>'+check('api',t('Backend','Бэкенд'))+
    check('internet',t('Internet','Интернет'))+extra+'</section></div>'+
    '<section class="dm-panel dm-history"></section><section class="dm-panel dm-chart"></section>';
  if (!history || history.id!==d.id) history={id:d.id,times:[],until:0};
  history.step=period(d.heartbeatIntervalSec)*1000;
  drawHistory(history);
  if (!history.until || history.until<=d.last || Date.now()-history.until>minute) readHistory(d,history);
}

const fields = ['heartbeatIntervalSec','apiCheckIntervalSec','internetCheckIntervalSec','inactivityTimeout'];
function writes(patch) {
  const {inactivityTimeout,...shared}=patch;
  const ops=[];
  if(Object.keys(shared).length) ops.push(['SHARED_SCOPE',shared]);
  if(inactivityTimeout!=null) ops.push(['SERVER_SCOPE',{inactivityTimeout:inactivityTimeout*1000}]);
  return ops;
}
function validUrl(text) {
  try {
    const u=new URL(text);
    return text.length<=512 && u.protocol==='https:' && !u.port &&
      !u.username && !u.password && !/[?#\s]/.test(text) && u.hostname.includes('.') &&
      !/^[\d.]+$/.test(u.hostname) && !/\.(local|localhost)$/.test(u.hostname);
  } catch (_) {return false;}
}
function settings(group) {
  const targets=(group?selection:devices.slice(0,1)).slice();
  if (!targets.length || editing) return;
  editing=true;
  const labels=[t('Heartbeat','Пинг'),t('Backend','Бэкенд'),t('Internet','Интернет'),t('Offline after','Порог офлайна')];
  const panel=document.createElement('div');
  panel.className='dm-shade';
  root.appendChild(panel);
  const close=()=>{if (!writing) {editing=false;panel.remove();render(true);}};
  panel.innerHTML='<form class="dm-panel"><h2>'+t('Monitoring settings','Настройки мониторинга')+'</h2>'+
    '<p>'+escapeText(group?t('All matching devices, all pages','Вся выборка со всех страниц'):targets[0].name)+
    ' · '+targets.length+'</p><div class="dm-fields">'+fields.map((key,i)=>
      '<label>'+labels[i]+' ('+sec()+')<input type="number" step="1" min="5" max="86400" name="'+key+'"></label>').join('')+
    '</div><label>'+t('External HTTPS URLs, one per line','Внешние HTTPS-адреса, по одному в строке')+
    '<textarea name="addresses" rows="3"></textarea></label><p>'+
    t('Only changed fields are saved. Leave fields blank to keep them. Enter [] to disable external checks.',
      'Сохраняются только изменения. Пустое поле оставляет значение без изменений. Введите [] для отключения внешних проверок.')+
    '</p><p class="dm-message" role="status"></p><footer><button type="button">'+t('Close','Закрыть')+
    '</button><button type="submit" class="primary" disabled>'+t('Review','Проверить')+'</button></footer></form>';
  const form=panel.querySelector('form');
  const msg=form.querySelector('.dm-message');
  const submit=form.querySelector('[type=submit]');
  const cancel=form.querySelector('[type=button]');
  const input=name=>form.elements.namedItem(name);
  cancel.onclick=close;
  let initial,confirmed=false;
  function show(data) {
    if (!panel.isConnected) return;
    for (const item of data) {
      if(fields.includes(item.key)) input(item.key).value=String(item.key==='inactivityTimeout'?item.value/1000:item.value);
      if(item.key==='internetUrls'){
        const v=Array.isArray(item.value)?item.value:JSON.parse(item.value);
        if(Array.isArray(v)) input('addresses').value=v.length?v.join('\n'):'[]';
      }
    }
    initial=Object.fromEntries(new FormData(form));
    submit.disabled=false;
  }
  if(group) show([]);
  else Promise.all([api(attr(targets[0],'SHARED')),api(attr(targets[0],'SERVER'))])
    .then(([shared,server])=>show(shared.concat(server)))
    .catch(()=>{msg.textContent=t('Cannot read settings','Не удалось загрузить параметры');});
  form.oninput=()=>{confirmed=false;submit.textContent=t('Review','Проверить');msg.textContent='';};
  form.onsubmit=async e=>{
    e.preventDefault();
    if (writing || !initial) return;
    const patch={};
    for(const k of fields){
      const value=input(k).value;
      if (value && value!==initial[k]) patch[k]=Number(value);
    }
    const raw=input('addresses').value.trim();
    if(raw && raw!==initial.addresses) {
      const urls=raw==='[]'?[]:raw.split(/\r?\n/).map(x=>x.trim()).filter(Boolean);
      if(urls.length>8 || !urls.every(validUrl)){
        msg.textContent=t('Use up to eight public HTTPS URLs on port 443, without credentials or queries.',
          'Укажите до восьми публичных HTTPS-адресов на порту 443 без параметров и логинов.');
        return;
      }
      patch.internetUrls=[...new Set(urls)];
    }
    const ops=writes(patch);
    if(!ops.length){msg.textContent=t('No changes','Изменений нет');return;}
    if(!confirmed){
      const risk=targets.filter(d=>(patch.inactivityTimeout ?? d.timeout/1000) <=
        (patch.heartbeatIntervalSec ?? period(d.heartbeatIntervalSec))).length;
      msg.textContent=Object.entries(patch).map(([k,v])=>k+' = '+JSON.stringify(v)).join(' · ')+
        (risk?' · '+t('Offline threshold ≤ heartbeat on ','Порог офлайна ≤ периода пинга у ')+risk:'');
      confirmed=true;
      submit.textContent=t('Apply to ','Применить для ')+targets.length;
      return;
    }
    writing=true;
    for(const el of form.elements) el.disabled=true;
    let done=0,errors=0;
    for(const d of targets) {
      if(!root) break;
      try {
        for(const [scope,body] of ops) await api(endpoint(d)+'/'+scope,body);
        done++;
      } catch (_) {errors++;}
      msg.textContent=done+errors+' / '+targets.length;
    }
    writing=false;
    cancel.disabled=false;
    msg.textContent=t('Saved on ','Сохранено для ')+done+
      (errors?t(' · Failed or partial writes: ',' · Сбоев, включая частичные: ')+errors:'');
  };
}
const detail=()=>self.ctx.settings.view==='device';
function click(event) {
  const button=event.target.closest('button[data-action]');
  if (!button || editing) return;
  const {action,id}=button.dataset;
  const sc=self.ctx.stateController;
  switch (action) {
    case 'lang':
      lang=lang==='en'?'ru':'en';
      try { localStorage.setItem('monitor.locale',lang); } catch (_) {}
      render(true);
      break;
    case 'filter': filter=id; page=1; drawList(); break;
    case 'prev': page--; drawList(); break;
    case 'next': page++; drawList(); break;
    case 'settings': settings(false); break;
    case 'batch': settings(true); break;
    case 'device': {
      const d=devices.find(v=>v.id===id);
      if(d) sc.openState('device',{entityId:{entityType:'DEVICE',id},entityName:d.name,
        list:{query,network,filter,page}},false);
      break;
    }
    case 'back': {
      const params={list:(sc.getStateParams()||{}).list||{}};
      if(sc.getStateIndex()>0)sc.navigatePrevState(0,params);
      else sc.updateState('default',params,false);
      break;
    }
  }
}
function render(force=false) {
  if(!root || editing) return;
  const old=devices.map(d=>d.networkType).join('|');
  devices=rows();
  const top=root.scrollTop;
  if(detail()) details(devices[0]);
  else if(force || !find('.dm-list') || old!==devices.map(d=>d.networkType).join('|')){
    const focused=find('input')===document.activeElement;
    overview();
    if(focused) find('input').focus();
  } else drawList();
  root.scrollTop=top;
}
self.onInit=()=>{
  root=self.ctx.$container[0].querySelector('.dm-root');
  const prev=(self.ctx.stateController.getStateParams()||{}).list || {};
  query=typeof prev.query==='string'?prev.query:'';
  filter=['online','offline','issue'].includes(prev.filter)?prev.filter:'all';
  network=prev.network||'';
  page=prev.page||1;
  try { lang=localStorage.getItem('monitor.locale')==='ru'?'ru':'en'; } catch (_) {}
  root.addEventListener('click',click);
  render(true);
  clock=setInterval(()=>render(),15000);
};
self.onDataUpdated=()=>{
  if (!renderTimer) renderTimer=setTimeout(()=>{renderTimer=null;render();},180);
};
self.onDestroy=()=>{
  clearInterval(clock);
  clearTimeout(renderTimer);
  if(root) root.removeEventListener('click',click);
  root=null;
  history=null;
  for(const request of requests)request.unsubscribe();
  requests.clear();
};
