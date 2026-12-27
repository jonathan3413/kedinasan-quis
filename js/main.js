(()=>{const C=window.KQ_CONFIG,db=supabase.createClient(C.SUPABASE_URL,C.SUPABASE_KEY),app=document.getElementById("app"),root=document.body.dataset.root||"",page=document.body.dataset.page;
const files={login:"index.html",dashboard:"dashboard.html",latihan:"latihan.html",sesi:"ujian.html",statistik:"statistik.html",peringkat:"peringkat.html",profil:"profil.html"};
const go=h=>{const[p,id]=h.split("/");location.href=root+(files[p]||`admin/${p}.html`)+(id?"?id="+encodeURIComponent(id):"")};
document.addEventListener("click",e=>{const a=e.target.closest('a[href^="#"]');if(a){e.preventDefault();go(a.hash.slice(1))}});
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>`&#${c.charCodeAt(0)};`);
const $=s=>app.querySelector(s), all=(s,f)=>app.querySelectorAll(s).forEach(f);
const rpc=async(n,a)=>{const{data,error}=await db.rpc(n,a);if(error)throw error;return data};
const logo=`<div class="brand"><img src="${root}assets/images/logo.jpg" alt="" onerror="this.onerror=null;this.src='${root}assets/images/logo-fallback.svg'">Kedinasan Quiz</div>`;
let profile,timer;
function layout(title,html){const fresh=!app.querySelector("main");app.innerHTML=`<aside>${logo}${(profile.role=="admin"?[["index","Ringkasan"],["users","Pengguna"],["soal","Bank soal"],["import","Import JSON"],["tryout","Tryout"],["konten","Halaman utama"],["analitik","Analitik soal"],["hasil","Hasil tryout"]]:[["dashboard","Dashboard"],["latihan","Latihan soal"],["statistik","Statistik"],["peringkat","Peringkat"],["profil","Profil dan pengaturan"]]).map(([h,l])=>`<a href="#${h}" ${h==page?'class="on"':""}><svg viewBox="0 0 24 24" aria-hidden="true"><path d="${/soal|latihan/.test(h)?"M4 4h16v16H4zM8 9h8M8 13h8":/statistik|analitik|hasil/.test(h)?"M5 20V10M12 20V4M19 20v-7":/profil|users/.test(h)?"M12 12a4 4 0 100-8 4 4 0 000 8zM4 21q8-10 16 0":"M4 11l8-7 8 7v9H4z"}"/></svg>${l}</a>`).join("")}<button id="out">Keluar</button></aside><main><header><button id="menu" aria-label="Menu">☰</button><h1>${title}</h1><span class="who"><b>${esc(profile.username[0].toUpperCase())}</b>${esc(profile.display_name||profile.username)}</span></header>${html}</main>`;
 if(fresh)$("main").classList.add("enter");$("main").addEventListener("click",e=>{if(!e.target.closest("#menu"))$("aside").classList.remove("open")});
 $("#menu").onclick=()=>$("aside").classList.toggle("open");
 $("#out").onclick=async()=>{await db.auth.signOut();go("login")}}
function login(){app.innerHTML=`<div class="auth"><section class="hero"><h2>Siap Menghadapi SKD Kedinasan?</h2><p>Latihan TWK, TIU, dan TKP dengan simulasi waktu, pembahasan, dan statistik perkembangan.</p></section><form class="card login">${logo}<label>Username<input name="u" required autocomplete="username"></label><label>Password<input name="p" type="password" required autocomplete="current-password"></label><button class="btn">Masuk</button><p role="alert"></p></form></div>`;
 $("form").onsubmit=async e=>{e.preventDefault();const f=e.target,b=f.querySelector("button");b.disabled=true;
  const{error}=await db.auth.signInWithPassword({email:f.u.value.trim().toLowerCase()+"@"+C.EMAIL_DOMAIN,password:f.p.value});
  if(error){$("[role=alert]").textContent="Username atau password salah, atau percobaan terlalu sering.";b.disabled=false}else route()}}
function latihan(){const opt=a=>a.map(x=>`<option>${x}</option>`).join("");
 layout("Latihan soal",`<form class="card"><label>Subtes<select name="s">${opt(["campuran","TWK","TIU","TKP"])}</select></label><label>Tingkat<select name="d">${opt(["campuran","mudah","sedang","sulit"])}</select></label><p id="stok"></p><label>Jumlah soal<input name="n" type="number" min="1" value="5" required></label><label>Durasi (menit, 0 = tanpa batas)<input name="m" type="number" min="0" max="300" value="10" required></label><button class="btn">Mulai</button><p role="alert"></p></form>`);
 const f=$("form");const pilih=new URLSearchParams(location.search).get("id");if(["TWK","TIU","TKP"].includes(pilih))f.elements.s.value=pilih;const stok=async()=>{const n=await rpc("stock",{p_sub:f.elements.s.value,p_diff:f.elements.d.value});$("#stok").textContent=`${n} soal tersedia`+(f.elements.s.value=="campuran"?", dibagi seimbang antar subtes":"");f.elements.n.max=n};
 f.elements.s.onchange=f.elements.d.onchange=stok;stok();
 f.onsubmit=async e=>{e.preventDefault();f.querySelector("button").disabled=true;try{go("sesi/"+await rpc("start_session",{p_sub:f.elements.s.value,p_diff:f.elements.d.value,p_count:+f.elements.n.value,p_minutes:+f.elements.m.value}))}catch(x){$("[role=alert]").textContent=x.message;f.querySelector("button").disabled=false}}}
async function sesi(id){const d=await rpc("get_session",{p_id:id});if(d.done)return hasil(d);
 let i=0,saving=Promise.resolve(),failed=false;const end=d.left==null?null:Date.now()+d.left*1000;
 const finish=async()=>{clearInterval(timer);await saving;await rpc("submit_session",{p_id:id});route()};
 const draw=()=>{const q=d.items[i];layout(`Soal ${i+1} dari ${d.items.length}`,`<p id="t"></p><div class="card"><p>${esc(q.sub)}</p><h2>${esc(q.q)}</h2>${q.o.map(o=>`<label class="opt"><input type="radio" name="a" value="${esc(o.k)}" ${o.k==q.answer?"checked":""}>${esc(o.t)}</label>`).join("")}<label class="opt"><input type="checkbox" id="flag" ${q.flag?"checked":""}>Tandai ragu-ragu</label><p role="alert">${failed?"Jawaban gagal disimpan. Pilih ulang.":""}</p></div>
 <div class="nav">${d.items.map((x,n)=>`<button data-n="${n}" class="${n==i?"on":""}">${n+1}${x.flag?" ?":x.answer?" ✓":""}</button>`).join("")}</div><button class="btn" id="prev">Sebelumnya</button> <button class="btn" id="next">Berikutnya</button> <button class="btn" id="end">Selesai</button>`);
  const save=()=>{const a={p_id:id,p_no:q.no,p_key:q.answer,p_flag:q.flag};saving=saving.then(()=>rpc("save_answer",a)).then(()=>{failed=false},()=>{failed=true;draw()})};
  all("[name=a]",r=>r.onchange=()=>{q.answer=r.value;save();draw()});$("#flag").onchange=e=>{q.flag=e.target.checked;save();draw()};
  all("[data-n]",b=>b.onclick=()=>{i=+b.dataset.n;draw()});$("#prev").onclick=()=>{i=Math.max(0,i-1);draw()};$("#next").onclick=()=>{i=Math.min(d.items.length-1,i+1);draw()};
  $("#end").onclick=()=>{const k=d.items.filter(x=>!x.answer).length;if(confirm(`${k} soal belum dijawab. Selesaikan sesi?`))finish()};tick()};
 const tick=()=>{if(!end)return;const s=Math.max(0,Math.ceil((end-Date.now())/1000));const t=$("#t");if(t)t.textContent=`Sisa waktu ${Math.floor(s/60)}:${String(s%60).padStart(2,"0")}`;if(!s)finish()};
 draw();if(end)timer=setInterval(tick,1000)}
function hasil(d){if(d.hidden)return layout("Hasil","<p>Jawaban tersimpan. Hasil dan pembahasan dibuka setelah jadwal tryout berakhir.</p>");const sub={};d.items.forEach(q=>{const x=sub[q.sub]??={n:0,p:0};x.n+=5;x.p+=q.o.find(o=>o.k==q.answer)?.s??0});
 const weak=Object.entries(sub).sort((a,b)=>a[1].p/a[1].n-b[1].p/b[1].n)[0];
 layout("Hasil",`<div class="card"><h2>${d.score}/${d.max} poin</h2>${Object.entries(sub).map(([k,v])=>`<p>${k}: ${v.p}/${v.n}</p>`).join("")}${d.score<d.max?`<p>Disarankan berlatih lagi: <b>${weak[0]}</b></p>`:""}</div>
 ${d.items.map(q=>`<div class="card"><h3>${q.no}. ${esc(q.q)}</h3>${q.o.map(o=>`<p>${esc(o.t)} <b>(${o.s} poin${o.k==q.answer?", jawaban Anda":""})</b></p>`).join("")}${q.answer?"":"<p>Tidak dijawab.</p>"}<p>${esc(q.e)}</p><button data-b="${q.no}">Simpan / batal simpan soal</button></div>`).join("")}`);all("[data-b]",b=>b.onclick=async()=>{try{alert(await rpc("toggle_bookmark",{p_id:d.id,p_no:+b.dataset.b})?"Disimpan":"Dihapus dari simpanan")}catch(e){alert(e.message)}})}
async function route(){clearInterval(timer);try{const{data:{session}}=await db.auth.getSession();
 if(!session)return page=="login"?login():go("login");
 ({data:profile}=await db.from("profiles").select("*").eq("id",session.user.id).single());
 if(!profile?.active){await db.auth.signOut();return page=="login"?login():go("login")}
 const id=new URLSearchParams(location.search).get("id"),adm=profile.role=="admin",isAdm=!!root;
 if(page=="login"||(page!="sesi"&&adm!=isAdm))return go(adm?"index":"dashboard");
 if(page=="konten"&&adm)return await window.KQ_KONTEN({layout,$,all,rpc,esc,db});
 if(isAdm)return await window.KQ_ADMIN(page,id,{layout,$,all,rpc,esc,go,db,me:profile});
 if(["statistik","peringkat","profil"].includes(page))return await window.KQ_USER(page,{layout,$,all,rpc,esc,db,me:profile,go});
 await(page=="latihan"?latihan():page=="sesi"?sesi(id):window.KQ_HOME({layout,$,all,rpc,esc,go}))}catch(e){app.innerHTML=`<p role="alert">Gagal memuat: ${esc(e.message)}. Periksa js/config.js, lalu muat ulang.</p>`}}
route()})();
