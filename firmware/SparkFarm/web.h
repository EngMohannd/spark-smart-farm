// =====================================================================
//  لوحة تحكم ويب محلية مدمجة: افتح http://IP-الجهاز أو http://spark-farm.local
//  تعمل بدون إنترنت وبدون تطبيق — من أي متصفح على نفس الشبكة
// =====================================================================
#pragma once
#include <Arduino.h>

static const char DASHBOARD_HTML[] PROGMEM = R"HTML(<!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>مزرعة سبارك الذكية</title>
<style>
:root{--g:#1f6b45;--g2:#2e8b57;--bg:#f3f5f4;--card:#fff;--mut:#6b7a72;--blue:#2366a8;--red:#c0392b;--amb:#d68910}
*{box-sizing:border-box}body{margin:0;font-family:system-ui,"Segoe UI",Tahoma,sans-serif;background:var(--bg);color:#1b2a22}
header{background:linear-gradient(135deg,#17573a,#2e8b57);color:#fff;padding:18px 16px 26px;border-radius:0 0 22px 22px}
header h1{margin:0;font-size:22px}header small{opacity:.8}
.big{font-size:44px;font-weight:700;margin:8px 0}.row{display:flex;gap:10px;flex-wrap:wrap}
.stat{flex:1;min-width:90px;text-align:center}.stat b{display:block;font-size:20px}
main{padding:14px;max-width:720px;margin:auto}
.card{background:var(--card);border-radius:16px;padding:14px;margin-bottom:12px;box-shadow:0 1px 3px #0001}
.card h3{margin:0 0 10px;font-size:16px}
.dev{display:flex;align-items:center;justify-content:space-between;padding:9px 0;border-bottom:1px solid #eef1ef}
.dev:last-child{border:0}.dev small{color:var(--mut);display:block}
.sw{width:50px;height:28px;border-radius:14px;background:#7c8a83;position:relative;cursor:pointer;border:0}
.sw::after{content:"";position:absolute;top:3px;right:3px;width:22px;height:22px;border-radius:50%;background:#fff;transition:.2s}
.sw.on{background:var(--g)}.sw.on::after{right:25px}
button.b{background:var(--blue);color:#fff;border:0;border-radius:12px;padding:10px 14px;font-size:15px;cursor:pointer}
button.r{background:var(--red)}select,input{padding:8px;border-radius:10px;border:1px solid #ccd5d0;font-size:15px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px}
.k{background:#f6f8f7;border-radius:12px;padding:10px}.k small{color:var(--mut)}.k b{display:block;font-size:22px}
.al{padding:8px 0;border-bottom:1px solid #eef1ef;font-size:14px}.s2{color:var(--red)}.s1{color:var(--amb)}
#login{position:fixed;inset:0;background:#000a;display:none;align-items:center;justify-content:center}
#login .card{width:300px}
.pill{display:inline-block;padding:4px 10px;border-radius:20px;background:#ffffff26;font-size:13px}
</style></head><body>
<header><small id="greet">مرحباً</small><h1 id="farm">مزرعة سبارك</h1>
<div class="row" style="justify-content:space-between;align-items:center;margin-top:8px">
<span class="pill" id="health">...</span><span class="pill" id="net"></span></div>
<div class="big"><span id="t">--</span>°م</div>
<div class="row"><div class="stat">رطوبة الهواء<b id="h">--</b></div><div class="stat">VPD<b id="vpd">--</b></div>
<div class="stat">EC<b id="ec">--</b></div><div class="stat">pH<b id="ph">--</b></div></div></header>
<main>
<div class="card"><h3>القطاعات</h3><div class="grid" id="zones"></div>
<div class="row" style="margin-top:10px;align-items:center">
<select id="zsel"><option value="1">القطاع 1</option><option value="2">القطاع 2</option><option value="3">القطاع 3</option></select>
<select id="zmin"><option>5</option><option selected>10</option><option>15</option><option>20</option></select> دقيقة
<button class="b" onclick="irrigate()">ابدأ الري</button><button class="b r" onclick="cmd({cmd:'stop'})">إيقاف الكل</button></div>
<div id="irr" style="margin-top:8px;color:var(--mut)"></div></div>
<div class="card"><h3>الأجهزة</h3><div id="devs"></div></div>
<div class="card"><h3>الخزان والتسميد</h3><div class="grid">
<div class="k"><small>مستوى الخزان</small><b id="lvl">--</b></div><div class="k"><small>حرارة المحلول</small><b id="wt">--</b></div>
<div class="k"><small>التدفق</small><b id="flow">--</b></div><div class="k"><small>ماء اليوم</small><b id="lit">--</b></div>
<div class="k"><small>حالة التسميد</small><b id="fst">--</b></div><div class="k"><small>سماد اليوم A/B/pH</small><b id="ftd" style="font-size:16px">--</b></div></div>
<div class="row" style="margin-top:10px;align-items:center">
<select id="fmode" onchange="cmd({cmd:'fert_mode',mode:+this.value})"><option value="0">التسميد متوقف</option>
<option value="1">تلقائي (EC/pH بالخزان)</option><option value="2">يدوي</option><option value="3">حقن مباشر أثناء الري</option></select>
<select id="dp"><option>A</option><option>B</option><option value="PH">pH</option></select>
<input id="dml" type="number" value="5" style="width:70px"> مل <button class="b" onclick="cmd({cmd:'dose',pump:dp.value,ml:+dml.value})">جرعة</button></div></div>
<div class="card"><h3>آخر التنبيهات</h3><div id="alerts"></div></div>
<p style="text-align:center;color:var(--mut);font-size:12px" id="foot"></p>
</main>
<div id="login"><div class="card"><h3>مفتاح التحكم</h3><input id="tok" placeholder="API Token" style="width:100%">
<p><button class="b" onclick="localStorage.tok=tok.value;login.style.display='none';poll()">دخول</button></p></div></div>
<script>
const DEV=[["fan","مروحة التهوية"],["light","الإنارة التكميلية"],["mist","الضباب/التبريد"],["mixer","خلاط السماد"],["fill","تعبئة الخزان"]];
const $=id=>document.getElementById(id);let S=null;
function hdr(){return{"Content-Type":"application/json","X-Token":localStorage.tok||""}}
async function cmd(o){try{const r=await fetch("/api/cmd",{method:"POST",headers:hdr(),body:JSON.stringify(o)});const j=await r.json();
if(r.status==401){$("login").style.display="flex";return}if(!j.ok)alert(j.msg);poll()}catch(e){alert("تعذر الاتصال")}}
function irrigate(){cmd({cmd:"irrigate",zone:+$("zsel").value,minutes:+$("zmin").value})}
function f(v,d=1,u=""){return v==null?"--":(+v).toFixed(d)+u}
function render(){const s=S.s,h=new Date().getHours();$("greet").textContent=h<12?"صباح الخير":"مساء الخير";
$("farm").textContent=S.name;$("t").textContent=f(s.t);$("h").textContent=f(s.h,0,"%");$("vpd").textContent=f(s.vpd,2);
$("ec").textContent=f(s.ec,2);$("ph").textContent=f(s.ph,1);
$("health").textContent=["كل شيء بخير ✓","يوجد تنبيه ⚠","حالة حرجة ⛔"][S.health];$("net").textContent="WiFi "+S.rssi+"dBm";
const M=["يدوي","تلقائي","مجدول"];let zh="";for(let i=0;i<3;i++){const run=S.irr.zone==i+1;
zh+=`<div class="k"><small>القطاع ${i+1} · ${M[S.irr.modes[i]]}</small><b>${f(s.soil[i],0,"%")}</b>
<small>${run?"يُروى الآن 💧":S.irr.q[i]?"في الانتظار":"متوقف"}</small></div>`}$("zones").innerHTML=zh;
$("irr").textContent=S.irr.zone?`يُروى القطاع ${S.irr.zone} — متبقٍ ${Math.ceil(S.irr.left/60)} دقيقة`:"";
let dh="";for(const[id,n]of DEV){const on=S.a[id],ov=S.ov.includes(id);dh+=`<div class="dev"><div>${n}<small>${on?"تعمل":"متوقفة"}${ov?" · تحكم يدوي":""}</small></div>
<button class="sw ${on?"on":""}" onclick="cmd({cmd:'actuator',id:'${id}',on:${!on}})"></button></div>`}$("devs").innerHTML=dh;
$("lvl").textContent=f(s.lvl,0,"%")+(s.low?" ⚠":"");$("wt").textContent=f(s.wt,1,"°");$("flow").textContent=f(s.flow,1," ل/د");
$("lit").textContent=f(s.lit,0," لتر");const FS={idle:"جاهز",dosing:"يحقن",mixing:"يخلط",settling:"استقرار"};
$("fst").textContent=FS[S.fert.state]||S.fert.state;$("ftd").textContent=S.fert.today.join(" / ")+" مل";$("fmode").value=S.fert.mode;
$("foot").textContent=`${S.id} · v${S.fw} · ${S.ip}`}
async function loadAlerts(){const r=await fetch("/api/cmd",{method:"POST",headers:hdr(),body:JSON.stringify({cmd:"alerts",n:8})});
const j=await r.json();if(!j.ok)return;$("alerts").innerHTML=j.data.map(a=>`<div class="al s${a.sev}">${a.msg}</div>`).join("")||"لا توجد تنبيهات"}
let lastSeq=-1;async function poll(){try{const r=await fetch("/api/state",{headers:hdr()});if(r.status==401){$("login").style.display="flex";return}
S=await r.json();render();if(S.alertSeq!=lastSeq){lastSeq=S.alertSeq;loadAlerts()}}catch(e){$("health").textContent="غير متصل"}}
poll();setInterval(poll,3000);
</script></body></html>)HTML";
