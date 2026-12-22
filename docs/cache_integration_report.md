# تقرير دمج الـ Data Cache في الـ RV32I Core (Phase 3, direct-mapped)

التاريخ: 2026-12-22. الأداة: `Verilator 5.020`. الكود: فرع `phase3a-cache` عند `f4a8089`، ومعه إضافة فحص الـ traps.

## 1. النتيجة

الـ cache (16 set × 16 byte) متركبة في `mem_stage` وشغالة مع الـ branch predictor والـ exceptions.

| الفحص | النتيجة |
|---|---|
| `make regress`: golden مقابل core بدون cache وبالـ cache | 38 برنامج، 0 failures |
| فحص الـ traps (`sw/check_traps.py`) على البناءين | 20 تشغيلة، 0 failures |
| الاتنين السابقين بـ `LATENCY` = 0 و1 و2 و5 | نجاح في كل القيم |
| `make -C tb/cache run` | نجاح، تغطية 167/167 |
| `make -C tb/cache seeds` | 6 seeds ناجحة |
| `make bp_test` | نجاح، 14 checks |

## 2. التغييرات في الـ core

- `rtl/cache.sv`: الـ direct-mapped cache.
- `rtl/cache_mem_backend.sv`: يوصل الـ cache بـ `dmem` كلمة كلمة بزمن قابل للضبط (`CACHE_MEM_LATENCY`، الافتراضي 2).
- `rtl/mem_stage.sv`: يركب الـ cache ويعمل byte/half select وextension ويطلع `mem_stall`. خيار `NO_CACHE` يرجع السلوك الأصلي.
- `rtl/core_top.sv`: أثناء `mem_stall` تتجمد IF وID وEX وEX/MEM، وMEM/WB يستقبل bubble. الـ redirect وتحديث الـ predictor وتسجيل `mepc_q`/`mcause_q` تتأجل. سجلات `wbh_*` تحتفظ بآخر write عشان الـ forwarding.

## 3. الـ Exceptions

التعليمة المسببة للـ trap لا توصل للـ cache ولا تعمل retire، والأحدث منها يتمسح، والتنفيذ يقفز إلى `0x100`. فحص الـ traps يتأكد من عدد الـ traps و`mepc_q` و`mcause_q` وعنوان أول تعليمة بعد الـ trap.

## 4. الأداء (cycles، backing latency = 2)

| البرنامج | بدون cache | مع cache | Hit rate |
|---|---|---|---|
| `cache_branch_over_stall` | 36 | 66 | 92.31% |
| `cache_byte_half_word` | 57 | 111 | 92.31% |
| `cache_stream_locality` | 579 | 786 | 57.14% |
| `cache_conflict` | 114 | 456 | 22.00% |
| `cache_sweep_evict` | 514 | 1210 | 0.00% |

بناء `NO_CACHE` يستخدم ذاكرة مثالية بدون تأخير، فالمقارنة دي لا تقيس فايدة الـ cache أمام ذاكرة بطيئة.

## 5. حدود التحقق

- `regress` يقارن برامج الـ exceptions مع الـ golden model لحد الـ trap فقط. بعد الـ trap الفحص مقتصر على القيم في القسم 3.
- في instruction address misaligned، الـ core يسجل `mepc` = العنوان الهدف (6) ويكتب `rd` للـ `jalr`. مواصفة RISC-V تسجل الـ exception على الـ `jalr` نفسه (4) بدون كتابة `rd`.
- الـ cache تخدم الـ data side فقط.

## 6. التشغيل

```bash
make clean
make build build_base && make regress
make -C tb/cache run
make -C tb/cache seeds
make bp_test
```
