-- Migration: make account / deck / card deletion work again.
--
-- duels.deck_id and duel_answers.word_id referenced decks/cards with
-- ON DELETE RESTRICT. Once a deck or card took part in a duel, deleting it
-- (or the whole account through delete_user_account()) failed with a foreign
-- key violation. The Word Battle feature has been removed from the app, so
-- these rows are no longer needed: switch both keys to ON DELETE CASCADE.

do $$
begin
  if to_regclass('public.duels') is not null then
    alter table public.duels
      drop constraint if exists duels_deck_id_fkey,
      add constraint duels_deck_id_fkey
        foreign key (deck_id) references public.decks(id) on delete cascade;
  end if;

  if to_regclass('public.duel_answers') is not null then
    alter table public.duel_answers
      drop constraint if exists duel_answers_word_id_fkey,
      add constraint duel_answers_word_id_fkey
        foreign key (word_id) references public.cards(id) on delete cascade;
  end if;
end $$;
