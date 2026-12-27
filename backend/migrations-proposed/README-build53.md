# Build 53 — note de préparation Storage (non appliquée)

La migration proposée `65_private_video_size_limit.sql` porte uniquement le plafond du bucket privé de 100 MiB à 250 MiB et vérifie en échec fermé le bucket privé, la limite de départ et les deux types vidéo. Elle ne modifie aucun objet média, aucune publication ni aucune ligne de base.

**Elle n’a pas été exécutée.** Avant approbation, il faut vérifier dans `konpsvqdyqrbmcfefabu` le plan et son plafond global de taille, la limite Storage effective, le type MIME autorisé, les policies d’upload, et l’historique appliqué. Le préflight refusera de toucher une configuration qui n’est pas exactement le baseline 100 MiB attendu. En cas de refus, ne pas contourner le préflight; réconcilier le schéma et la migration history.

L’app Build 53 utilise un envoi fichier-vers-Storage (sans charger toute la vidéo dans un `Data` en mémoire), conserve l’original et applique la même limite côté client (250 MiB). Le serveur doit être configuré et validé avant de distribuer ce comportement; un dépassement renvoyé par Storage donne un message explicite. Cette voie d’envoi standard n’est pas encore un transfert TUS reprenable après coupure réseau.

**Tests requis avant release :** tailles proches de la limite, rejet côté serveur, upload interrompu, intégrité de l’original, permissions Storage/RLS avec compte ordinaire et identité managée. Aucun test de production ne s’est produit pendant l’audit.
