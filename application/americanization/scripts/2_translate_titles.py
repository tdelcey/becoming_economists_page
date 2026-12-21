"""English version of every title: French titles are translated by machine.

Model: Helsinki-NLP/opus-mt-fr-en (MarianMT), on the CPU (about 15 minutes).

Input : website_data/americanization/corpus.parquet
Output: website_data/americanization/titles_en.parquet (thesis_id, title_en)
"""
from pathlib import Path

import pandas as pd
import torch
from transformers import MarianMTModel, MarianTokenizer

DATA = Path.home() / "cloud/data/phd_data/website_data/americanization"
MODEL = "Helsinki-NLP/opus-mt-fr-en"
BATCH = 32
torch.set_num_threads(8)

corpus = pd.read_parquet(DATA / "corpus.parquet", columns=["thesis_id", "title", "title_language"])
french = corpus[corpus.title_language == "fr"].reset_index(drop=True)
print(f"{len(french)} titles to translate", flush=True)

tokenizer = MarianTokenizer.from_pretrained(MODEL)
model = MarianMTModel.from_pretrained(MODEL).eval()

# by length, so that each batch has titles of similar length (less padding)
order = french.title.str.len().sort_values().index
translations = {}
with torch.inference_mode():
    for k in range(0, len(order), BATCH):
        rows = order[k:k + BATCH]
        batch = tokenizer(french.title[rows].tolist(), return_tensors="pt", padding=True,
                          truncation=True, max_length=256)
        output = model.generate(**batch, num_beams=2, max_new_tokens=256)
        for row, text in zip(rows, tokenizer.batch_decode(output, skip_special_tokens=True)):
            translations[row] = text
        if k % (BATCH * 50) == 0:
            print(f"{k + len(rows)} / {len(french)}", flush=True)
french["title_en"] = pd.Series(translations)

titles = corpus.merge(french[["thesis_id", "title_en"]], on="thesis_id", how="left")
titles["title_en"] = titles.title_en.fillna(titles.title)

titles[["thesis_id", "title_en"]].to_parquet(DATA / "titles_en.parquet", index=False)
print("done", flush=True)
