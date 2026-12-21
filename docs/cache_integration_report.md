# تقرير دمج الـ Data Cache في الـ RV32I Core (Phase 3 - direct-mapped)

التاريخ: 2026-12-21 · الأداة: `Verilator 5.020` (نفس إصدار WSL عندك).

## 1. النتيجة

الـ cache الـ direct-mapped (16 set × 16 byte) اتركّب في `mem_stage` وبيشتغل مع الـ core كامل، وكل برامج الاختبار بتطابق الـ `golden_model.py`.

| الفحص | النتيجة |
|---|---|
| Regression (12 برنامج): golden مقابل core بدون cache مقابل core بالـ cache | 12/12 نجاح |
| أزمنة backing memory (0 و1 و2 و5 cycles زيادة لكل beat) | 12/12 في كل الأزمنة |
| تشغيل بقيم ابتدائية عشوائية (`--x-initial unique` و`+verilator+rand+reset+2`) | 24/24 |
| الـ cache TB المستقل (`tb/cache/tb_cache.sv`) على `rtl/cache.sv` | `167/167` تغطية، 6 seeds ناجحة |
| الـ build تحت `-Wall` | تحذيرات `UNUSEDSIGNAL` فقط في `ex_stage.sv` و`wb_stage.sv` (الأصلية، من غير تغيير) |

## 2. اللي اتغيّر في الـ core

1. **`rtl/cache.sv`**: نفس الـ cache المختبرة، بنفس الـ ports والـ parameters بتاعة الـ stub.
2. **`rtl/cache_mem_backend.sv` (جديد)**: بيوصّل الـ cache بـ `dmem` كلمة كلمة (`size = word`) ويدّي handshake عبر `mem_resp_ready` مع latency قابلة للضبط (`+define+CACHE_MEM_LATENCY=n`، الافتراضي 2).
3. **`rtl/mem_stage.sv`**: بيركّب الـ cache، وبيعمل byte/half select وsign/zero extension (كان `dmem` بيعملها جواه)، وبيطلّع `mem_stall = req_valid && !resp_ready`. `+define+NO_CACHE` بيرجّع السلوك الأصلي (للمقارنة).
4. **`rtl/core_top.sv`**:
   - لما `mem_stall = 1`: IF وIF/ID وID/EX وEX/MEM بيتجمّدوا، وMEM/WB بياخد bubble (فمفيش retire مكرر في `retire_log.txt`).
   - `jump_fire = jump_taken_ex && !mem_stall`: الـ jump/branch المتجمّد في EX ميعملش redirect إلا لما يتحرك فعلاً.
   - **Forwarding holder (`wbh_*`)**: بيحتفظ بآخر write اتعمله retire. من غيره، instruction متجمّدة في EX ممكن تفقد الـ forwarding من MEM/WB بعد أول cycle من الـ stall وتاخد operand قديم. اتأكدت بـ mutant: تعطيله بيخلّي `cache_stall_forwarding.hex` يفشل (`x6` بيطلع `0` بدل `0xe`).
   - أسماء `memwb_*_q` اللي `tb_core.sv` بيعتمد عليها متغيرتش، و`tb_core.sv` نفسه متعدلش.
5. **برامج اختبار جديدة** (`sw/gen_cache_tests.py` بيولّدها): byte/half/word مع extension، conflict thrash، streaming locality، سلاسل dependent loads، sweep بيعمل evictions على كل الـ sets، forwarding عبر الـ stall، وbranch فوق stall.

## 3. أداء (cycles، backing latency = 2)

| البرنامج | بدون cache | مع cache | Hit rate |
|---|---|---|---|
| `cache_byte_half_word` | 57 | 111 | 92.3 % |
| `cache_stream_locality` | 753 | 960 | 57.1 % |
| `cache_conflict` | 132 | 474 | 22.0 % |
| `cache_sweep_evict` | 672 | 1368 | 0 % |

الـ baseline هنا `dmem` مثالي (latency صفر)، فالـ cache بتزوّد cycles طبيعياً. الفايدة بتظهر مع ذاكرة فعلية بطيئة. القياس يتغيّر بـ `make build LATENCY=<n>`. الـ hit rate بيتحسب من `+cache_stats` عند نهاية المحاكاة.

## 4. تحفظات

- **Misaligned access:** الـ `golden_model.py` بيعمل trap والـ core لسه مفيهوش trap logic (Phase 2). في `test_exc_misalign_store.hex` الـ core بيطابق الـ golden لحد الـ trap، وبعدها سلوك الـ store غير المحاذى غير معرّف (الـ cache بتتعامل مع العنوان كـ aligned word). الـ regression بيقارن لحد الـ trap في الحالة دي.
- الـ cache بتخدم **الـ data side بس**. الـ `if_stage` والـ `imem` والـ `tlb` متغيّروش.
- الـ stall بيجمّد الـ pipeline كله لحد ما الـ cache ترد، ودي أبسط سياسة صحيحة.
- لو الـ Makefile عندك مختلف، الملفات اللازمة بالترتيب: `rv32i_pkg.sv` الأول، وبعدها باقي الـ `rtl/*.sv`. محتاج `--trace` (عشان `$dumpfile` في `tb_core.sv`) و`--timescale 1ns/1ps` (عشان `tb_core.sv` هو الوحيد اللي فيه `timescale`).

## 5. التشغيل (WSL)

```
make build           # core مع الـ cache  -> obj_cache/
make build_base      # core بدون cache    -> obj_base/
make regress         # golden مقابل baseline مقابل cached
make run PROGRAM=tb/programs/cache_stream_locality.hex
make cache_tb        # الـ testbench المستقل للـ cache
make -C tb/cache seeds
make build LATENCY=5 # تغيير latency الذاكرة
```
