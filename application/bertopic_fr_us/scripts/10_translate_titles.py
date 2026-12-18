"""Machine translation into English of the French theses' titles written in French.

Only used to compare the words of French and American theses inside the same topic
(index.qmd, "Inside a shared topic"): the topics themselves are found on the original
titles (3_bertopic.py). Model: Helsinki-NLP/opus-mt-fr-en (MarianMT), on the CPU.

Input : website_data/bertopic_fr_us/corpus.parquet; period.yml
Output: website_data/bertopic_fr_us/titles_machine_translated.parquet (thesis_id, title_en)
"""
from pathlib import Path

import pandas as pd
import torch
import yaml
from transformers import MarianMTModel, MarianTokenizer

HERE = Path(__file__).parent
DATA = Path.home() / "cloud/data/phd_data/website_data/bertopic_fr_us"
MODEL = "Helsinki-NLP/opus-mt-fr-en"
BATCH = 32
torch.set_num_threads(6)

period = yaml.safe_load((HERE / "period.yml").read_text())
corpus = pd.read_parquet(DATA / "corpus.parquet")
french = corpus[(corpus.country == "France") & (corpus.title_language == "fr")
                & corpus.year.between(period["year_min"], period["year_max"])].reset_index(drop=True)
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
french[["thesis_id", "title_en"]].to_parquet(DATA / "titles_machine_translated.parquet")
print("done", flush=True)
