window.KQ_HOME=async function home(ctx){const{layout,$,all,rpc,esc,go}=ctx;
 const[s,t,st,c,bm,...n]=await Promise.all([rpc("my_sessions"),rpc("list_tryouts"),rpc("my_stats",{p_days:30}),rpc("home_content"),rpc("my_bookmarks"),...["TWK","TIU","TKP","campuran"].map(x=>rpc("stock",{p_sub:x,p_diff:"campuran"}))]);
 const h=st.days.at(-1),open=s.filter(x=>!x.submitted_at&&!x.tryout_id),baru=t.filter(x=>!x.session&&x.open).length,tgl=x=>new Date(x).toLocaleString("id-ID",{timeZone:"Asia/Jakarta"});
 const banners=c.filter(x=>x.kind=="banner");
 layout("Dashboard",`${baru?`<p class="card" role="status">Notifikasi: ${baru} tryout sedang dibuka.</p>`:""}<div class="grid"><div>
 ${banners.length?banners.map(x=>`<section class="banner">${KQ_RENDER(x.blocks)}</section>`).join(""):`<section class="banner"><img src="assets/images/banner.svg" alt=""><h2>Siap Menghadapi SKD Kedinasan?</h2><p>Latihan TWK, TIU, dan TKP dengan simulasi waktu dan pembahasan soal.</p><a class="btn light" href="#latihan">Mulai Latihan</a></section>`}
 ${c.filter(x=>x.kind=="konten").map(x=>`<section class="card">${KQ_RENDER(x.blocks)}</section>`).join("")}
 <h2>Tryout</h2>${t.map(x=>`<div class="card"><b>${esc(x.title)}</b><p>${x.minutes} menit, ${tgl(x.starts_at)} sampai ${tgl(x.ends_at)} WIB. ${x.done?"Selesai":x.session?"Sedang berlangsung":"Belum mulai"}</p>${x.session?`<a class="btn" href="#sesi/${x.session}">${x.done?"Lihat hasil":"Lanjutkan"}</a>`:x.open?`<button class="btn" data-t="${x.id}">Ikut</button>`:""}</div>`).join("")||"<p>Belum ada tryout.</p>"}
 <section class="panel"><h2>Latihan Populer</h2><div class="two" id="cards">${[["TWK","Tes Wawasan Kebangsaan"],["TIU","Tes Intelegensia Umum"],["TKP","Tes Karakteristik Pribadi"],["campuran","Simulasi SKD"]].map(([k,l],i)=>`<div class="card" data-c="${k} ${l}"><b>${l}</b><p>${n[i]} soal tersedia</p><a class="btn" href="#latihan/${k}">Mulai Latihan</a></div>`).join("")}</div></section>
 <h2>Riwayat</h2>${s.filter(x=>x.submitted_at).map(x=>`<a class="card row" href="#sesi/${x.id}"><span>${tgl(x.submitted_at)} WIB</span><b>${x.score==null?"Menunggu hasil":`${x.score}/${x.max_score}`}</b></a>`).join("")||"<p>Belum ada riwayat.</p>"}</div>
 <div><input id="cari" placeholder="Cari latihan..." aria-label="Cari latihan">
 <div class="card"><h2>Belum selesai</h2>${open.map(x=>`<p>${tgl(x.created_at)}<br><a class="btn" href="#sesi/${x.id}">Lanjutkan</a> <button data-h="${x.id}">Hapus</button></p>`).join("")||`<p>Tidak ada. <a href="#latihan">Mulai latihan</a></p>`}</div>
 <div class="card"><h2>Hari ini</h2><p>${h.sesi} sesi, ${h.poin} poin</p></div>
 <div class="card"><h2>Statistik 30 hari</h2>${st.subs.map(x=>`<div class="bar"><span>${x.sub}</span><i><b style="width:${100*x.poin/x.maks}%"></b></i><span>${x.poin}/${x.maks}</span></div>`).join("")||"<p>Belum ada data.</p>"}<a href="#statistik">Lihat Semua</a></div>
 <div class="card"><h2>Soal disimpan</h2>${bm.map(x=>`<p><a href="#sesi/${x.id}">${esc(x.q)}</a></p>`).join("")||"<p>Belum ada.</p>"}</div></div></div>`);
 $("#cari").oninput=e=>all("[data-c]",x=>x.hidden=!x.dataset.c.toLowerCase().includes(e.target.value.toLowerCase()));
 all("[data-t]",b=>b.onclick=async()=>{if(!confirm("Mulai tryout? Waktu langsung berjalan."))return;try{go("sesi/"+await rpc("join_tryout",{p_id:b.dataset.t}))}catch(e){alert(e.message)}});
 all("[data-h]",b=>b.onclick=async()=>{if(!confirm("Hapus progres sesi ini?"))return;await rpc("delete_session",{p_id:b.dataset.h});home(ctx)})};
