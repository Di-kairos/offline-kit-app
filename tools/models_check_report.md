# Сверка models: каталог ↔ Hugging Face ↔ гайд

Дата проверки (UTC): 2026-12-03 18:07. Скрипт: `tools/models_check.py`. User-Agent: `offline-kit-app-models-check/0.1`.

| id | HTTP | gated ок | лицензия ок | размер API vs каталог | sha | соответствие гайду |
|---|---|---|---|---|---|---|
| gemma-4-12b-it-mlx-4bit | 200 | нет | да | 6773394640 vs 6773394640 (+0.00%, siblings) | `f45bda5639cf187cd5f127a5484813f5f1e3a6ad` | совпадает |
| gemma-4-12b-it-mlx-8bit | 200 | нет | да | 12748557851 vs 12748557851 (+0.00%, siblings) | `f74b9a78b9c0347e0f765d9cce7ed08a80079f33` | совпадает |
| gemma-4-26b-a4b-it-mlx-4bit | 200 | нет | да | 15641261763 vs 15641261763 (+0.00%, siblings) | `79290e197d238113e50abe4cbd4731b65288f88e` | совпадает |
| gpt-oss-120b-mxfp4-q8 | 200 | нет | да | 63414991226 vs 63414991226 (+0.00%, siblings) | `81e5ac3ad0af6efb1298a8e8c7a10ed2990c137b` | намеренно иной репо (mlx-community/gpt-oss-120b-MXFP4-Q8), см. заметки |

## Проблемы

Нет.

## Заметки

- gemma-4-12b-it-mlx-4bit: формат mlx, без heretic/uncensored/abliterated
- gemma-4-12b-it-mlx-8bit: формат mlx, без heretic/uncensored/abliterated
- gemma-4-26b-a4b-it-mlx-4bit: формат mlx, без heretic/uncensored/abliterated
- gpt-oss-120b-mxfp4-q8: гайд даёт heretic-сборку nightmedia/gpt-oss-120b-heretic-v2-mxfp4-q8-hi-mlx; в каталоге обычная mlx-community/gpt-oss-120b-MXFP4-Q8 (SPEC §4)
- gpt-oss-120b-mxfp4-q8: формат mlx, без heretic/uncensored/abliterated
