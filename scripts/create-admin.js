// Jalankan di komputer sendiri: npm run create-admin (membaca .env)
const { createClient } = require('@supabase/supabase-js');
const { SUPABASE_URL: url, SUPABASE_SERVICE_ROLE_KEY: key, ADMIN_USERNAME: name, ADMIN_BOOTSTRAP_PASSWORD: password, EMAIL_DOMAIN = 'kedinasan.internal' } = process.env;
if (!url || !key || !name || !password) { console.error('Lengkapi .env'); process.exit(1); }
if (/CONTOH|abcdefghijklmnop/.test(url + key + password) || password.length < 8 || !/[a-z]/i.test(password) || !/\d/.test(password)) { console.error('Isi .env masih contoh, atau password kurang dari 8 karakter / tanpa huruf dan angka.'); process.exit(1); }
(async () => {
  const db = createClient(url, key, { auth: { persistSession: false } });
  const { data, error } = await db.auth.admin.createUser({ email: `${name}@${EMAIL_DOMAIN}`, password, email_confirm: true });
  if (error) { console.error(error.message); process.exit(1); }
  const r = await db.from('profiles').update({ role: 'admin' }).eq('id', data.user.id);
  console.log(r.error ? r.error.message : 'Admin siap.');
})();
