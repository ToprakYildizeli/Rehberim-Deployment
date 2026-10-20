#!/bin/sh
# YKS uretiminde KORUMALI hesaplarin verisi degisti mi diye bakar.
# Hicbir sey YAZMAZ, yalniz okur — uretimde calistirmak guvenlidir.
#
# Korumali hesaplar (kullanici talimati, 20 Ekim 2026):
#   counselor id 1  Toprak          (Volkandsfd Yildizeli, 67 ogrenci)
#   counselor id 2  Merve Doganay   (0 ogrenci)
#   counselor id 7  Ahmet Doganay   (3 ogrenci)
# Bu hesaplara ve bagli verilerine DOKUNULMAZ. Betik bunu her migration
# oncesi/sonrasi sayiyla dogrular.
#
# Kullanim:
#   cd ~/Desktop/Rehberim/Rehberim-Backend        # (once: railway link)
#
#   ../Rehberim-Deployment/scripts/korumali-kontrol.sh al          # migration ONCESI
#   # ... migration + dagitim ...
#   ../Rehberim-Deployment/scripts/korumali-kontrol.sh karsilastir # migration SONRASI
#
# `karsilastir` fark bulursa 1 ile cikar — CI'da ya da bir kapida
# kullanilabilir.
#
# Secenekler (ortam degiskeni):
#   KORUMA_DIZIN  dosyalarin yazilacagi yer  (varsayilan ~/Desktop/Rehberim/yedekler/koruma)
#   KORUMA_PORT   yerel tunel portu          (varsayilan 55433 — yedek-al.sh 55432 kullaniyor)
#   KORUMA_IDS    korumali counselor id'leri (varsayilan 1,2,7)
#   PSQL          psql yolu                  (varsayilan /opt/homebrew/opt/libpq/bin/psql)
#
# NEDEN "HICBIR SEY DEGISMESIN" DEMIYOR
#   Ahmet hoca CANLI kullanici: `al` ile `karsilastir` arasinda bir odev
#   isaretlerse yeni satir olusur. "Degisiklik yok" bekleyen bir kontrol
#   bunu ariza sanip her seferinde yanlis alarm verirdi — ve yanlis alarm
#   veren kontrol, iki hafta sonra kimsenin bakmadigi kontroldur.
#
#   Ayrim su: MESRU kullanim satir EKLER, BOZUK migration satir KAYBEDER.
#   Bu yuzden olcut esitlik degil, KAPSAMA:
#       once'ki her satir sonra da duruyor mu?
#   Yeni satirlar normaldir ve bilgi olarak raporlanir (sayisi anormalse
#   gozunuze carpar: "3 yeni gorev" beklenir, "5000 yeni gorev" carpilma
#   demektir).
#
# NE YAKALAR / NE YAKALAMAZ
#   Yakalar : satir silinmesi, satirin kapsam disina dusmesi (ornegin
#             counselor/student bagi koparsa satir artik kumeye girmez),
#             birincil anahtar degismesi, beklenmedik cogalma.
#   Yakalamaz: var olan bir satirin ALAN degerinin degismesi. Butun tabloya
#             checksum almak, yeni bir sutun eklendiginde de degisirdi
#             (yanlis alarm). Alan bazli dogrulama gerekirse `yedek-al.sh`
#             dokumunu karsilastir.
#
# BASELINE NE ZAMAN TAZELENIR
#   Bir migration temiz gectikten SONRA yeni bir `al` al. Boylece bir
#   sonraki karsilastirma dar olur. Ayni baseline'i haftalarca kullanmak da
#   calisir, yalniz "yeni satir" listesi birikir.
#
# !! Cikti dosyasi ad/soyad icermez, yalniz sayi ve ozet — repo disinda
#    tutmak yine de dogru, `yedekler/` bilerek git disinda.
set -eu

KOMUT="${1:-}"
case "$KOMUT" in
    al|karsilastir) ;;
    *) echo "Kullanim: korumali-kontrol.sh <al|karsilastir>" >&2; exit 2 ;;
esac

DIZIN="${KORUMA_DIZIN:-$HOME/Desktop/Rehberim/yedekler/koruma}"
PORT="${KORUMA_PORT:-55433}"
IDS="${KORUMA_IDS:-1,2,7}"
PSQL="${PSQL:-/opt/homebrew/opt/libpq/bin/psql}"
SERVIS=Postgres

# --- 1. Araclar -------------------------------------------------------------
command -v railway >/dev/null || { echo "railway CLI yok: brew install railway" >&2; exit 1; }
[ -x "$PSQL" ] || { echo "psql yok: $PSQL (brew install libpq)" >&2; exit 1; }

# --- 2. Dogru proje mi ------------------------------------------------------
# Korumali hesaplar YALNIZ YKS'de. LGS'ye baglanip "temiz" demek, en kotu
# yanlis guven olurdu: sorgu bos doner ve fark cikmaz.
PROJE="$(railway status --json 2>/dev/null \
    | python3 -c 'import sys,json; print(json.load(sys.stdin).get("name",""))' 2>/dev/null || true)"
[ -n "$PROJE" ] || { echo "Bu dizin bir Railway projesine bagli degil. Once: railway link" >&2; exit 1; }
case "$PROJE" in
    *lgs*|*LGS*) echo "DUR: bagli proje '$PROJE' LGS gibi duruyor. Korumali hesaplar YKS'de." >&2; exit 1 ;;
esac

# --- 3. Kimlik bilgileri ----------------------------------------------------
DEG="$(railway variables -s "$SERVIS" --kv 2>/dev/null || true)"
[ -n "$DEG" ] || { echo "'$SERVIS' servisinin degiskenleri okunamadi." >&2; exit 1; }
oku() { printf '%s\n' "$DEG" | sed -n "s/^$1=//p" | head -1; }
PGUSER_="$(oku PGUSER)"; PGDB_="$(oku PGDATABASE)"; PGPASS_="$(oku PGPASSWORD)"
[ -n "$PGUSER_" ] && [ -n "$PGDB_" ] && [ -n "$PGPASS_" ] \
    || { echo "PGUSER/PGDATABASE/PGPASSWORD eksik." >&2; exit 1; }

# --- 4. Tunel ---------------------------------------------------------------
mkdir -p "$DIZIN"
GUNLUK="$(mktemp -t railway-tunel-koruma)"
railway connect "$SERVIS" --tunnel-only --port "$PORT" >"$GUNLUK" 2>&1 &
TUNEL=$!
temizle() { kill "$TUNEL" 2>/dev/null || true; rm -f "$GUNLUK"; }
trap temizle EXIT INT TERM

calistir() { PGPASSWORD="$PGPASS_" "$PSQL" -h 127.0.0.1 -p "$PORT" -U "$PGUSER_" -d "$PGDB_" -tA "$@"; }

printf 'Tunel aciliyor (port %s)' "$PORT"
i=0
until calistir -c 'select 1' >/dev/null 2>&1; do
    i=$((i + 1)); [ "$i" -gt 40 ] && { echo; echo "Tunel acilmadi:" >&2; cat "$GUNLUK" >&2; exit 1; }
    printf '.'; sleep 1
done
echo " hazir."

# --- 5. Sorgu ---------------------------------------------------------------
# Korumali kumeyi BIR kez tanimlayip her tabloyu ona gore sayiyoruz. Tablo
# adlari buyuk harf icerdigi icin ("Rehberim_task") cift tirnak sart —
# tirnaksiz yazilirsa Postgres kucuk harfe cevirir ve tablo bulunamaz.
#
# Her satir:  <tablo>|<satir sayisi>|<birincil anahtarlar, virgulle, sirali>
#
# Ozet (md5) degil ID'lerin KENDISI yaziliyor: karsilastirma kapsama
# testi yapiyor ("once'ki her id sonra da var mi"), bunun icin iki kumenin
# farkini almak gerekiyor ve ozetten fark alinamaz. Maliyet onemsiz —
# en buyuk tablo 5235 satir, yani ~30 KB metin.
SORGU=$(cat <<SQL
with r as (select unnest(string_to_array('$IDS', ','))::int as id),
     o as (select s.id from accounts_student s join r on s.counselor_id = r.id),
     p as (select w.id from "Rehberim_weeklyprogram" w where w.student_id in (select id from o)),
     k as (select b.id from "Rehberim_book" b where b.student_id in (select id from o)),
     e as (select x.id from "Rehberim_examresult" x where x.student_id in (select id from o)),
     v as (select distinct ps.parent_id as id from accounts_parent_students ps
           where ps.student_id in (select id from o))
select * from (
  select 'accounts_counselor'           t, count(*) n, string_agg(id::text, ',' order by id) h from accounts_counselor         where id in (select id from r)
  union all select 'accounts_student',          count(*), string_agg(id::text, ',' order by id) from accounts_student          where id in (select id from o)
  union all select 'accounts_user(rehber)',     count(*), string_agg(id::text, ',' order by id) from accounts_user             where id in (select user_id from accounts_counselor where id in (select id from r))
  union all select 'accounts_user(ogrenci)',    count(*), string_agg(id::text, ',' order by id) from accounts_user             where id in (select user_id from accounts_student where id in (select id from o))
  union all select 'accounts_parent',           count(*), string_agg(id::text, ',' order by id) from accounts_parent           where id in (select id from v)
  union all select 'accounts_parent_students',  count(*), string_agg(student_id::text || '-' || parent_id::text, ',' order by student_id, parent_id) from accounts_parent_students where student_id in (select id from o)
  union all select 'accounts_parentaccess',     count(*), string_agg(id::text, ',' order by id) from accounts_parentaccess     where student_id in (select id from o)
  union all select 'accounts_parentinvite',     count(*), string_agg(id::text, ',' order by id) from accounts_parentinvite     where student_id in (select id from o)
  union all select 'accounts_parentalconsent',  count(*), string_agg(id::text, ',' order by id) from accounts_parentalconsent  where student_id in (select id from o)
  union all select 'weeklyprogram',             count(*), string_agg(id::text, ',' order by id) from "Rehberim_weeklyprogram"  where id in (select id from p)
  union all select 'task',                      count(*), string_agg(id::text, ',' order by id) from "Rehberim_task"           where program_id in (select id from p)
  union all select 'examresult',                count(*), string_agg(id::text, ',' order by id) from "Rehberim_examresult"     where id in (select id from e)
  union all select 'subjectnet',                count(*), string_agg(id::text, ',' order by id) from "Rehberim_subjectnet"     where exam_result_id in (select id from e)
  union all select 'book',                      count(*), string_agg(id::text, ',' order by id) from "Rehberim_book"           where id in (select id from k)
  union all select 'booktopic',                 count(*), string_agg(id::text, ',' order by id) from "Rehberim_booktopic"      where book_id in (select id from k)
  union all select 'topicprogress',             count(*), string_agg(id::text, ',' order by id) from "Rehberim_topicprogress"  where student_id in (select id from o)
  union all select 'goal',                      count(*), string_agg(id::text, ',' order by id) from "Rehberim_goal"           where student_id in (select id from o)
  union all select 'calendarevent',             count(*), string_agg(id::text, ',' order by id) from "Rehberim_calendarevent"  where counselor_id in (select id from r) or student_id in (select id from o)
  union all select 'tasktype',                  count(*), string_agg(id::text, ',' order by id) from "Rehberim_tasktype"       where counselor_id in (select id from r)
  union all select 'publisher',                 count(*), string_agg(id::text, ',' order by id) from "Rehberim_publisher"      where counselor_id in (select id from r)
  union all select 'achievement',               count(*), string_agg(id::text, ',' order by id) from "Rehberim_achievement"    where counselor_id in (select id from r)
  union all select 'blockdurationdefault',      count(*), string_agg(id::text, ',' order by id) from "Rehberim_blockdurationdefault" where counselor_id in (select id from r)
  union all select 'programtemplate',           count(*), string_agg(id::text, ',' order by id) from "Rehberim_programtemplate" where counselor_id in (select id from r)
  union all select 'counselorpreferences',      count(*), string_agg(id::text, ',' order by id) from "Rehberim_counselorpreferences" where counselor_id in (select id from r)
) x order by t;
SQL
)

if [ "$KOMUT" = "al" ]; then
    DOSYA="$DIZIN/korumali-$(date +%Y%m%d-%H%M%S).sayim"
    {
        echo "# korumali counselor id: $IDS"
        echo "# proje: $PROJE"
        echo "# zaman: $(date '+%Y-%m-%d %H:%M:%S')"
        calistir -F'|' -c "$SORGU"
    } > "$DOSYA"
    chmod 600 "$DOSYA"
    SATIR="$(grep -vc '^#' "$DOSYA" || true)"
    [ "${SATIR:-0}" -gt 0 ] || { echo "DOGRULAMA BASARISIZ: sorgu bos dondu" >&2; rm -f "$DOSYA"; exit 1; }
    echo "Anlik goruntu alindi: $DOSYA  ($SATIR tablo)"
    grep -v '^#' "$DOSYA" | awk -F'|' '{ printf "  %-26s %6s\n", $1, $2 }'
    exit 0
fi

# --- karsilastir ------------------------------------------------------------
ONCE="$(ls -1t "$DIZIN"/korumali-*.sayim 2>/dev/null | head -1 || true)"
[ -n "$ONCE" ] || { echo "Karsilastirilacak anlik goruntu yok. Once: korumali-kontrol.sh al" >&2; exit 1; }

SIMDI="$(mktemp -t korumali-simdi)"
calistir -F'|' -c "$SORGU" > "$SIMDI"

echo "Referans : $ONCE"
echo "Simdi    : uretim ($PROJE)"
echo

# Olcut esitlik DEGIL kapsama: once'ki her id sonra da duruyor mu?
# Yeni id'ler normaldir (Ahmet hoca calisiyor) ve bilgi olarak raporlanir.
python3 - "$ONCE" "$SIMDI" <<'PY'
import sys

def oku(yol):
    d = {}
    for satir in open(yol, encoding='utf-8'):
        satir = satir.rstrip('\n')
        if not satir or satir.startswith('#'):
            continue
        parca = satir.split('|', 2)
        if len(parca) < 3:
            continue
        tablo, _sayi, idler = parca
        d[tablo] = set(filter(None, idler.split(',')))
    return d

once, simdi = oku(sys.argv[1]), oku(sys.argv[2])

kayip_var = False
yeni_satir = []

print(f"  {'tablo':26} {'once':>7} {'sonra':>7} {'kayip':>7} {'yeni':>6}")
for t in sorted(set(once) | set(simdi)):
    a, b = once.get(t, set()), simdi.get(t, set())
    kayip, yeni = a - b, b - a
    if not kayip and not yeni:
        continue
    isaret = '  <-- KAYIP' if kayip else ''
    print(f"  {t:26} {len(a):>7} {len(b):>7} {len(kayip):>7} {len(yeni):>6}{isaret}")
    if kayip:
        kayip_var = True
        ornek = sorted(kayip, key=lambda x: (len(x), x))[:10]
        print(f"      kayip id: {', '.join(ornek)}" + (" ..." if len(kayip) > 10 else ""))
    elif yeni:
        yeni_satir.append((t, len(yeni)))

print()
if kayip_var:
    print("!! KAYIP SATIR VAR — korumali hesaplardan veri dusmus.")
    print("   Bu ya silinme ya da kapsam disina dusme demek (ornegin bir FK")
    print("   koptu ve satir artik kumeye girmiyor). Ikisi de ariza.")
    print()
    print("   Devam ETME. Yedekten geri donus: Rehberim-Deployment/docs/runbook.md")
    sys.exit(1)

if yeni_satir:
    toplam = sum(n for _, n in yeni_satir)
    print(f"TEMIZ — hicbir satir kaybolmamis. {toplam} yeni satir var:")
    for t, n in yeni_satir:
        print(f"  +{n:<5} {t}")
    print()
    print("Yeni satir beklenen durumdur (canli kullanim). Sayilar makul degilse")
    print("— ornegin yuzlerce yeni gorev — cogalma olabilir, bakmakta fayda var.")
else:
    print("TEMIZ — korumali hesaplarin verisinde hicbir degisiklik yok.")
sys.exit(0)
PY
SONUC=$?
rm -f "$SIMDI"
exit $SONUC
