// Générateur des 1 160 publications TEXTE originales NovaMeet (12 profils éditoriaux).
// Usage : bun backend/content/scripts/generate-texts.ts  -> backend/content/texts/<username>.json
// Aucun chiffre présenté comme fait ; les questions/insolites restent formulées en questions.
import { writeFileSync, mkdirSync } from "node:fs";
import { join } from "node:path";

type Profile = {
  u: string; count: number; tags: string[]; topics: string[];
  cx: string[]; ny: string[]; seed: string[];
};
const P = (
  u: string, count: number, tags: string[], topics: string[],
  cx: string[], ny: string[], seed: string[],
): Profile => ({ u, count, tags, topics, cx, ny, seed });

const PROFILES: Profile[] = [
  P("novameet.official", 100, ["NovaMeet", "MEETBEYONDBORDERS", "Communaute"], [
    "un premier mot échangé avec quelqu'un qu'on ne connaissait pas", "une rencontre qui commence par un simple bonjour",
    "un avatar qui raconte une personnalité", "une conversation qui dure plus longtemps que prévu",
    "un centre d'intérêt partagé avec des inconnus", "un direct improvisé entre passionnés",
    "un petit message qui lance une grande discussion", "une communauté qui se retrouve chaque jour",
    "un profil découvert par hasard et jamais quitté", "une question posée à toute la communauté",
    "un souvenir de rencontre marquant", "un centre d'intérêt qui rassemble des générations",
    "une histoire racontée en quelques lignes", "un thème qui revient dans toutes les conversations",
    "une première publication qui donne le sourire", "un échange dans une autre langue, sans stress",
    "un rendez-vous hebdomadaire entre membres", "une passion qu'on n'osait pas dire à voix haute",
    "un commentaire qui a tout changé", "une rencontre née d'un simple centre d'intérêt",
    "un moment passé ensemble en direct", "une idée de publication à partager",
    "un surnom trouvé par la communauté", "un week-end passé à discuter entre passionnés",
    "une question toute bête qui relance tout", "un rituel du matin dans la communauté",
    "une photo floue devenue un grand souvenir", "un débat amical qui se termine en fous rires",
    "une langue apprise mot après mot, ensemble", "un premier appel qui n'en finit jamais",
  ], [
    "les vœux de Noël à toute la communauté", "une carte de vœux envoyée à tous les membres",
    "les guirlandes qui brillent dans les discussions", "un fil rempli de vœux du monde entier",
    "le réveillon vu depuis vos fenêtres", "les traditions de Noël de chaque pays membre",
    "un Noël raconté en photos et en mots", "la magie des fêtes dans toutes les langues",
  ], [
    "les vœux de Nouvel An à toute la communauté", "un fil de résolutions gentilles pour 2027",
    "les feux d'artifice racontés depuis vos villes", "un premier message de l'année, ensemble",
  ], [
    "Bienvenue dans la communauté ! Ici, les rencontres commencent souvent par une simple question. Vous, c'est quoi votre premier mot ?",
    "NovaMeet, c'est MEET BEYOND BORDERS : des personnes, des passions, des langues différentes, et toujours une bonne raison de discuter.",
    "Petit sondage : vous préférez découvrir de nouvelles personnes le matin ou le soir ? Répondez en commentaire !",
    "Derrière chaque profil, il y a une histoire. La vôtre, elle commence comment ?",
    "Ce soir on lit vos messages : racontez-nous une rencontre qui vous a marqué, même minuscule.",
    "Astuce communauté : un pseudo clair et une bio sincère donnent envie d'échanger. Vous avez déjà changé les vôtres ?",
    "Question du jour : quelle langue aimeriez-vous pratiquer ici, même juste pour dire bonjour ?",
    "Merci à toutes celles et ceux qui font vivre les discussions chaque jour. On se retrouve en commentaire !",
  ]),
  P("nova.funny", 100, ["NovaFunny", "Humour", "FouRire"], [
    "le chat qui s'assoit sur ton clavier au pire moment", "le collègue qui confond réunion et sieste",
    "le parapluie oublié dès qu'il pleut", "la chaussette qui disparaît dans la machine",
    "le réveil qui sonne cinq minutes trop tard", "le GPS qui fait faire un détour inutile",
    "le voisin musicien du dimanche matin", "la tartine qui tombe toujours du mauvais côté",
    "le mot de passe oublié juste devant la file", "le frigo qui résonne à minuit",
    "le survêtement porté comme tenue de gala", "l'alarme testée un dimanche à 7 h",
    "le miroir qui juge ton mardi", "la réunion qui pouvait être un message",
    "le chargeur introuvable quand la batterie crie", "le café renversé sur des notes propres",
    "le chat qui juge tes choix de vie", "la file d'attente qui change dès que tu la rejoins",
    "le parapluie retourné par le vent", "le voisin qui tond à l'aube",
    "le mot oublié au moment de parler", "la sieste plus longue que prévue",
    "le bouton d'ascenseur appuyé dix fois", "le repas brûlé cinq minutes avant l'arrivée des invités",
    "le réveil programmé pour la mauvaise heure", "le selfie raté à la treizième tentative",
    "la météo annoncée soleil, vécue en averse", "le colocataire qui finit la dernière part",
    "le miroir de la salle de sport à 6 h", "le message vocal écouté en plein open space",
  ], [
    "le Père Noël coincé dans la cheminée imaginaire", "le pull de Noël qui gratte et qui brille",
    "les guirlandes emmêlées depuis l'année dernière", "le sapin qui penche dès le 24 décembre",
    "la dinde qui refuse de dorer", "le cadeau emballé avec du scotch partout",
    "les invités qui arrivent avec la buche déjà entamée", "le chat au milieu des boules de Noël",
  ], [
    "les résolutions du Nouvel An abandonnées le 2 janvier", "le réveillon très calme du canapé",
    "les confettis retrouvés en mars", "le « demain je m'y mets » du 1er janvier",
  ], [
    "Pourquoi les plongeurs plongent-ils toujours en arrière ? Parce que sinon, ils tomberaient dans le bateau. Merci, on sort.",
    "Mon super-pouvoir : entendre le frigo depuis l'autre pièce, surtout à minuit.",
    "Team « je prépare tout la veille » ou team « on verra au réveil » ? Répondez en commentaire !",
    "Les chats ne tapent pas sur la porte pour sortir. Ils tapent pour que tu te lèves. Nuance importante.",
    "Devinette humour : pourquoi le livre de maths est-il triste ? Parce qu'il a trop de problèmes ! Vous aviez trouvé ?",
    "J'ai dit à mon GPS « recalculer » et il m'a respecté. Nous sommes depuis en très bons termes.",
    "Astuce survie : quand la file avance lentement, c'est toujours celle d'à côté qui va vite. Toujours.",
    "Mon cardio du jour : courir après le bus en tenant un café. Et vous, votre exploit sportif du week-end ?",
  ]),
  P("nova.beauty", 100, ["NovaBeauty", "Beaute", "Skincare"], [
    "une routine simple adaptée à ton type de peau", "le bon démaquillage du soir, sans stress",
    "un blush posé au bon endroit", "le mascara qui ne fait pas de paquet",
    "une crème légère pour les matins pressés", "le pinceau propre avant chaque maquillage",
    "une hydratation régulière de la peau", "le fond de teint qui ne marque pas les zones sèches",
    "une coiffure rapide pour les jours chargés", "le gloss qui tient sans coller",
    "un masque posé pendant une pause détente", "le sourcil brossé qui change tout le regard",
    "une protection solaire appliquée chaque matin", "le rouge à lèvres testé avant de sortir",
    "un nettoyage doux le soir", "la crème de nuit appliquée en massant légèrement",
    "un look lumineux avec peu de produits", "les mains hydratées avant le coucher",
    "un vernis frais pour le week-end", "le miroir bien éclairé pour se préparer",
    "une routine courte quand le temps manque", "le choix d'une teinte qui te va vraiment",
    "un soin des lèvres avant l'hiver", "le démaquillage des yeux en douceur",
    "une initiation au contouring tout en légèreté", "les cheveux hydratés avant le brushing",
    "un parfum porté avec parcimonie", "la poudre appliquée seulement où il faut",
    "un rituel beauté qui détend vraiment", "le test d'un produit nouveau sur une petite zone",
  ], [
    "un maquillage lumineux pour le réveillon", "des lèvres rouges pour les photos de fête",
    "un regard doré spécial Noël", "une coiffure douce pour la soirée du 24",
    "les paillettes dosées juste comme il faut", "un soin éclat avant les fêtes",
    "le vernis rouge de Noël", "un look festif mais confortable",
  ], [
    "un rituel beauté tout doux pour commencer 2027", "une routine éclat pour le jour de l'An",
    "les soins cocooning de la première semaine de janvier", "un nouveau départ beauté, en douceur",
  ], [
    "Règle d'or : une peau bien hydratée accepte presque tout le maquillage. Vous êtes team crème légère ou crème riche ?",
    "Petit test : appliquez votre fond de teint en tapotant, pas en frottant. Votre rendu change ? Racontez en commentaire.",
    "Team sourcils naturels ou team sourcils dessinés ? Répondez en commentaire, on est curieux !",
    "Le démaquillage du soir, c'est 2 minutes qui changent tout le lendemain matin. Vous le faites en rentrant ou au coucher ?",
    "Astuce : un peu de blush au sommet des pommettes illumine un visage fatigué. Vous avez votre teinte préférée ?",
    "Question douceur : masque en tissu ou masque en crème, vous choisissez quoi pour une pause détente ?",
    "Les pinceaux propres, c'est la base d'un beau teint. À quand remonte votre dernier nettoyage ? Soyez honnêtes !",
    "Un look réussi commence par une peau préparée, pas par dix produits. Vous êtes plutôt minimaliste ou fan des routines longues ?",
  ]),
  P("nova.fashion", 100, ["NovaFashion", "Mode", "Style"], [
    "un jean bien coupé pour tous les jours", "une veste qui donne du caractère à un look simple",
    "des baskets blanches avec presque tout", "un foulard qui réchauffe et qui stylise",
    "une pièce vintage trouvée en friperie", "un manteau long pour l'hiver",
    "une robe qui tourne bien quand on bouge", "des chaussettes colorées qui dépassent",
    "un sac pratique mais élégant", "une chemise blanche bien repassée",
    "un look monochrome très facile à porter", "des bottes qui vont avec tout l'hiver",
    "une ceinture qui transforme une tenue", "un t-shirt basique mais bien coupé",
    "une jupe plissée pour bouger librement", "un pull doux porté sur une chemise",
    "des accessoires dorés dosés avec goût", "un chapeau qui affirme une silhouette",
    "une robe longue pour une soirée simple", "un pantalon fluide très confortable",
    "une écharpe XXL digne d'un film d'hiver", "des sneakers montantes très tendance",
    "un blazer cintré sur un haut simple", "une pièce colorée au milieu du noir",
    "un look de marché du dimanche", "une médaille discrète qui signe le style",
    "une casquette portée en arrière", "une jupe en jean intemporelle",
    "un ensemble assorti prêt en deux minutes", "une seconde main chinée avec fierté",
  ], [
    "une tenue de réveillon qui brille sans en faire trop", "une robe dorée pour le 24 au soir",
    "un costume festif avec une touche colorée", "le pull de Noël chic des fêtes",
    "des paillettes assumées le soir du réveillon", "un look velours pour la soirée de Noël",
    "les accessoires rouges des fêtes", "une tenue confortable pour un long réveillon",
  ], [
    "un look neuf pour la soirée du 31", "une tenue pailletée pour entamer 2027", "le premier look de janvier, tout doux",
    "les tendances mode que vous attendez en 2027",
  ], [
    "Team jean ou team jupe pour une journée confortable ? Répondez en commentaire, débat ouvert !",
    "Une belle tenue commence par des chaussures propres. Vous êtes d'accord ou c'est la coupe de la veste qui compte le plus ?",
    "La friperie, c'est un jeu de patience : la pièce parfaite finit toujours par apparaître. Votre meilleure trouvaille ?",
    "Astuce style : quand un look semble vide, ajoutez une couche (veste, foulard) plutôt qu'un produit de plus.",
    "Question mode : vous gardez les vêtements « presque » bien mis ou vous les donnez ? Soyez honnêtes en commentaire !",
    "Le monochrome, c'est facile et élégant. Vous osez le total look blanc cet hiver ?",
    "Un bon manteau peut porter toute une semaine de tenues. Le vôtre, il ressemble à quoi ?",
    "Team baskets ou team bottes quand il pleut ? Répondez en commentaire !",
  ]),
  P("nova.gaming", 100, ["NovaGaming", "Gaming", "Esport"], [
    "une partie en équipe qui se termine en fous rires", "un nouveau jeu testé entre amis",
    "un setup simple mais confortable pour jouer", "un boss battu après dix essais",
    "une soirée jeux de société en famille", "un speedrun regardé en direct",
    "un casque confortable pour les longues sessions", "un personnage customisé à ton image",
    "un tournoi entre amis le week-end", "un vieux jeu redécouvert avec nostalgie",
    "une manette qui devient presque une extension de la main", "un jeu coopératif où chacun a un rôle",
    "une partie classée qui monte le cœur très haut", "un mod qui change complètement un jeu",
    "un éclairage de pièce pensé pour jouer", "une communauté qui commente en direct",
    "un défi entre amis lancé pour la semaine", "un jeu d'exploration sans pression",
    "une musique de jeu qui reste en tête des jours", "un niveau caché trouvé par hasard",
    "une session courte mais intense", "un jeu de cartes à emporter partout",
    "une rivalité amicale qui dure depuis des années", "un personnage secondaire devenu préféré",
    "une nuit blanche de lancement... ou presque", "un écran bien réglé pour ne pas fatiguer les yeux",
    "une partie en famille où les règles changent souvent", "un jeu musical qui fait danser le salon",
    "une chasse aux succès trophée après trophée", "un clan qui recrute des joueurs du soir",
  ], [
    "une playlist de jeux pour les soirées de Noël", "un défi gaming spécial fêtes entre amis",
    "les jeux cocooning à lancer près du sapin", "un tournoi familial de Noël",
    "les cadeaux gaming qui font vraiment plaisir", "une session jeux après le repas de réveillon",
    "le décor de Noël installé sur le setup", "les jeux d'hiver à découvrir pendant les fêtes",
  ], [
    "un premier défi gaming de l'année 2027", "les jeux que vous attendez le plus en 2027",
    "une résolution gaming bien dosée pour janvier", "votre première partie de l'année, racontée en commentaire",
  ], [
    "Team jeu solo exploratoire ou team multijoueur entre potes ? Répondez en commentaire !",
    "Quel est le boss qui vous a fait transpirer le plus longtemps ? Racontez en commentaire, on veut des dramas.",
    "Astuce setup : la lumière derrière l'écran change tout le confort visuel. Vous avez testé ?",
    "Petite anecdote : votre première victoire en ligne, vous vous en souvenez comme si c'était hier ?",
    "Question gaming : rejouer un vieux favori ou toujours foncer vers la nouveauté ?",
    "Un bon casque change une session entière. Le vôtre, il est plutôt micro ouvert ou silence total ?",
    "Défi du jour : finissez un niveau sans regarder un tutoriel. Vous relevez le gant ?",
    "La musique d'un jeu peut rester en tête des jours. Laquelle vous obsède en ce moment ?",
  ]),
  P("nova.food", 100, ["NovaFood", "Food", "Cuisine"], [
    "des pâtes simples mais vraiment réussies", "un petit-déjeuner pris sans se presser",
    "une soupe maison qui réchauffe", "un dessert rapide pour les invités surprises",
    "le pain grillé parfait du matin", "une salade composée pleine de couleurs",
    "un plat mijoté qui parfume toute la maison", "les crêpes du dimanche en famille",
    "une sauce maison facile à retenir", "un goûter partagé après l'école ou le travail",
    "une quiche improvisée avec les restes", "le goût d'un fruit mûr à point",
    "un riz sauté plein de légumes croquants", "une tarte aux fruits de saison",
    "le chocolat fondu qui fait tout pardonner", "une boisson chaude réconfortante le soir",
    "les épices qui changent un plat ordinaire", "un pique-nique improvisé dans un parc",
    "la planche de fromages du week-end", "un brunch entre amis le dimanche",
    "les légumes rôtis au four tout simplement", "un gâteau moelleux sans prise de tête",
    "le marché du matin et ses odeurs", "une recette de grand-mère transmise à l'oral",
    "le repas préparé à quatre mains", "un sandwich construit comme une œuvre d'art",
    "la soupe de légumes du placard", "un dessert en verrine prêt en dix minutes",
    "les herbes fraîches ciselées au dernier moment", "un café ou un thé bien accompagné",
  ], [
    "une recette festive facile pour le réveillon", "la bûche maison à préparer ensemble",
    "les biscuits de Noël à décorer en famille", "un chocolat chaud bien épicé pour les fêtes",
    "le menu de Noël simple qui impressionne", "les verrines festives à préparer la veille",
    "la dinde ou le plat principal des fêtes, version facile", "les spécialités de Noël de votre région",
  ], [
    "une galette ou un dessert pour bien commencer 2027", "les plats réconfortants de la première semaine de janvier",
    "une résolution cuisine douce pour la nouvelle année", "le premier brunch de 2027, raconté en commentaire",
  ], [
    "Team pâtes ou team riz quand le frigo est presque vide ? Répondez en commentaire !",
    "Le secret d'une bonne soupe : laisser les légumes transpirer avant l'eau. Vous faisiez déjà comme ça ?",
    "Question gourmande : dessert d'abord ou plat principal d'abord quand les deux sont prêts ? Débat ouvert !",
    "Astuce cuisine : goûtez avant de saler. Votre cuisine change de niveau en une seconde.",
    "Votre recette de secours quand des invités débarquent ? Racontez en commentaire, on prend des notes.",
    "Petite anecdote : le plat raté le plus mémorable de votre vie, c'était quoi ?",
    "Les crêpes du dimanche, c'est toute une cérémonie. Vous êtes team sucre, confiture ou pâte à tartiner ?",
    "Un four qui sent bon, c'est déjà la moitié du repas. Qu'est-ce qui mijote chez vous en ce moment ?",
  ]),
  P("nova.animals", 100, ["NovaAnimals", "Animaux", "Pets"], [
    "un chat qui dort en pleine forme au milieu du salon", "un chien qui court après une balle sans jamais se lasser",
    "un lapin qui explore chaque coin de la maison", "un oiseau qui chante dès le matin",
    "un poisson qui vous suit du regard", "un hamster qui remplit ses joues de graines",
    "un cheval majestueux au lever du soleil", "une tortue qui avance à son rythme, imperturbable",
    "un chaton qui découvre son reflet", "un chien qui apporte toujours la même peluche",
    "un perroquet qui répète les mots de la maison", "une chèvre curieuse qui grimpe partout",
    "un chat qui choisit toujours la place la plus chaude", "un canard qui trottine derrière sa maman",
    "un hérisson qui renifle tout sur son passage", "un cochon d'Inde qui couine à l'heure du repas",
    "une vache qui regarde passer le train", "un âne qui brait au lever du jour",
    "un papillon qui choisit une seule fleur", "une abeille affairée dans le jardin",
    "un chat qui surveille la maison depuis la fenêtre", "un chien qui suit son humain partout",
    "une poule qui creuse le jardin avec sérieux", "un chaton qui chasse une ombre",
    "un renard aperçu au crépuscule", "une grenouille qui saute de feuille en feuille",
    "un panda qui mange son bambou tranquillement", "un pingouin qui glisse sur la glace",
    "un koala qui dort dans son arbre", "un suricate en vigie pour son groupe",
  ], [
    "les animaux et leurs décorations de Noël", "un chat qui joue avec les boules du sapin",
    "les chiens en tenue de fête, version sage", "les animaux de la ferme en mode hiver",
    "un lapin au milieu des cadeaux de Noël", "les oiseaux du jardin en hiver",
    "les traditions de Noël vues par les refuges", "un animal qui reçoit son premier cadeau",
  ], [
    "les animaux et le calme de la première semaine de janvier", "un chien qui profite des balades de l'hiver",
    "les résolutions douces pour prendre soin de vos animaux en 2027", "le premier câlin de l'année raconté en commentaire",
  ], [
    "Les chats ont un super-pouvoir : dormir n'importe où sauf dans le panier acheté exprès. Le vôtre, il dort où ?",
    "Team chien sportif ou team chat philosophe ? Répondez en commentaire !",
    "Question animaux : votre compagnon a-t-il un rituel complètement inutile mais adorable ? Racontez !",
    "Un lapin qui court partout à 3 h du matin, c'est un sport. Vous aviez déjà vécu ça ?",
    "Petite anecdote : la bêtise la plus mémorable de votre animal, on veut tout savoir en commentaire.",
    "Les yeux d'un chaton qui découvre le monde, c'est quelque chose. Vous vous souvenez du premier regard du vôtre ?",
    "Astuce bien-être : un coin calme et chaud aide beaucoup les animaux timides. Le vôtre, il a son coin préféré où ?",
    "Devinette : sur quatre pattes le matin, sur deux le jour et sur trois le soir... c'est l'humain (l'énigme de l'âge) ! Une autre devinette demain ?",
  ]),
  P("nova.buzz", 100, ["NovaBuzz", "Buzz", "Tendances"], [
    "une vidéo courte qui tourne en boucle", "un défi lancé entre amis sur les réseaux",
    "un mème qui résume parfaitement une journée", "une tendance mode vue partout cette semaine",
    "un son qui revient en boucle dans les vidéos", "une expression nouvelle que tout le monde répète",
    "un challenge photo entre collègues", "une anecdote insolite racontée en commentaire",
    "un filtre amusant testé par toute la famille", "une chorégraphie apprise en dix minutes",
    "un sujet qui divise tout le monde en douceur", "une mode de cuisine vue partout",
    "un jeu de mots devenu le refrain du jour", "une playlist du moment partagée entre amis",
    "un événement local dont tout le monde parle", "une invention du quotidien testée en vidéo",
    "un duel de styles lancé en story", "une question simple qui enflamme les commentaires",
    "un souvenir collectif retrouvé en photos", "une tendance déco vue chez les voisins",
    "un défi dessin en un seul trait", "une blague reprise en boucle au bureau",
    "un lieu devenu célèbre en quelques jours", "une recette virale testée à la maison",
    "un classement amical entre morceaux du moment", "une photo avant/après qui impressionne",
    "un phénomène météo raconté par vos voisins", "une tradition locale devenue virale",
    "un accessoire aperçu partout dans la rue", "une info insolite vérifiée ensemble en commentaire",
  ], [
    "une tendance de Noël vue partout cette année", "les décorations de Noël les plus originales",
    "une anecdote de Noël racontée par la communauté", "le défi photo de Noël du moment",
    "les chansons de Noël qui reviennent chaque année", "un secret bien gardé du réveillon en famille",
    "les tendances cadeaux de cette fin d'année", "une tradition de Noël racontée du monde entier",
  ], [
    "les tendances à suivre pour commencer 2027", "le premier buzz de l'année raconté en commentaire",
    "les prédictions amicales pour 2027, sans pression", "un phénomène du Nouvel An raconté depuis votre ville",
  ], [
    "Team matin tôt ou team couche-tard quand une tendance sort ? Répondez en commentaire !",
    "Quelle expression entendez-vous partout en ce moment ? On parie que vos réponses vont diverger.",
    "Petit débat : les vidéos courtes, vous les regardez jusqu'au bout ou vous zappez vite ?",
    "Anecdote : la tendance que vous avez testée « juste pour voir » et adoptée pour de bon, c'était quoi ?",
    "Question buzz : un lieu de votre ville est devenu célèbre en ligne ? Racontez en commentaire !",
    "Le mème du jour résume votre semaine en une image. Lequel vous feriez passer ?",
    "Astuce : avant de partager une info insolite, vérifiez la source. Vous, vous vérifiez comment ?",
    "Devinette express : plus je suis pris, plus je laisse de traces... un selfie ! Vous aviez trouvé ?",
  ]),
  P("nova.sport", 90, ["NovaSport", "Sport", "Motivation"], [
    "une séance courte mais bien faite le matin", "une course douce dans un parc le week-end",
    "un défi de pas relevé en famille", "une séance de vélo tranquille après le travail",
    "un match regardé entre amis avec passion", "une séance de renforcement à la maison",
    "un étirement doux après une longue journée", "une marche rapide du dimanche matin",
    "un entraînement en musique qui donne la pêche", "une première séance après une pause",
    "un record personnel battu de quelques secondes", "un sport nouveau testé avec des copains",
    "une séance de natation revigorante", "un cours collectif plein d'énergie",
    "une balade à pied qui fait du bien à la tête", "un défi de gainage lancé au bureau",
    "une sortie en roller ou en skate entre amis", "un match de foot improvisé au parc",
    "une séance de yoga douce pour se recentrer", "un trajet à vélo plutôt que la voiture",
    "une montée d'escaliers prise comme un jeu", "un entraînement avec un proche qui motive",
    "une compétition locale suivie en direct", "un échauffement souvent oublié mais essentiel",
    "une session de danse qui fait transpirer", "un objectif simple tenu toute la semaine",
    "une randonnée courte avec une belle vue", "un réveil sportif avant le petit-déjeuner",
    "une séance d'abdos devant une série", "un sport de raquette entre voisins",
  ], [
    "un défi hivernal doux pour rester actif en décembre", "une marche de Noël au grand air",
    "un entraînement cocooning à la maison en hiver", "les sports d'hiver racontés par la communauté",
    "un défi de pas spécial fêtes de fin d'année", "une séance courte avant le réveillon",
    "le sport qui fait du bien pendant les fêtes", "une balade hivernale en famille entre les repas",
  ], [
    "une première séance douce pour entamer 2027", "un objectif sportif simple pour janvier",
    "le défi de pas du Nouvel An entre amis", "votre premier entraînement de l'année raconté en commentaire",
  ], [
    "Team course du matin ou team séance du soir ? Répondez en commentaire !",
    "Petite victoire du jour : quelle séance, même courte, vous a fait du bien ? Racontez en commentaire.",
    "Astuce motivation : préparer ses affaires la veille change tout le lendemain. Vous testez ce soir ?",
    "Question sport : reprendre doucement après une pause, vous faites comment ? Partagez vos rituels.",
    "Un bon échauffement évite beaucoup de douleurs. Vous êtes team échauffement ou team « j'y vais direct » ?",
    "Défi amical : marcher après le repas, dix minutes, toute la semaine. Qui relève le gant ?",
    "La musique change une séance entière. Votre morceau qui donne des ailes, c'est lequel ?",
    "Raconter son sport en commentaire, c'est déjà commencer. Vous pratiquez quoi en ce moment ?",
  ]),
  P("nova.travel", 90, ["NovaTravel", "Voyage", "Monde"], [
    "une petite ruelle colorée découverte au hasard", "un marché local plein d'odeurs et de couleurs",
    "un train qui traverse de beaux paysages", "une vue au lever du soleil depuis une colline",
    "un café pris sur une petite place animée", "une balade le long d'un canal au crépuscule",
    "un musée consacré à l'histoire d'une ville", "une plage calme hors saison",
    "un village de montagne sous la neige", "une librairie ancienne dans une vieille rue",
    "un ferry qui traverse une baie scintillante", "un parc au printemps plein de fleurs",
    "une terrasse pour regarder les passants", "un château visité en fin d'après-midi",
    "une rue piétonne pleine de boutiques locales", "un phare qui guide les bateaux au loin",
    "une forêt tranquille pour une pause nature", "un lac bordé de sentiers de balade",
    "une ville nouvelle découverte à pied", "un pont célèbre photographié de nuit",
    "une île atteinte en petit bateau", "un marché de nuit rempli de spécialités",
    "une gare ancienne pleine de charme", "un belvédère avec vue sur toute la ville",
    "une route de campagne bordée d'arbres", "un jardin secret derrière une porte en bois",
    "une place centrale animée le soir", "un village de pêcheurs au petit matin",
    "une balade en forêt après la pluie", "une capitale découverte en quelques jours",
  ], [
    "un marché de Noël plein de lumières et d'odeurs", "une tradition de Noël racontée depuis une autre ville",
    "les vitrines féeriques des rues en décembre", "un sapin géant installé sur la place centrale",
    "les spécialités chaudes des marchés de Noël", "une balade hivernale dans une ville illuminée",
    "le réveillon passé loin de chez soi, raconté en commentaire", "une coutume de Noël d'un autre pays qui vous intrigue",
  ], [
    "vos destinations rêvées pour voyager en 2027", "un premier voyage de l'année raconté en commentaire",
    "les traditions du Nouvel An vues depuis vos voyages", "une résolution voyage douce pour 2027",
  ], [
    "Team train panoramique ou team road-trip en voiture ? Répondez en commentaire !",
    "Votre plus belle découverte de voyage, c'était un lieu célèbre ou un coin oublié ? Racontez en commentaire.",
    "Astuce voyage : une journée sans programme prévu réserve souvent les plus belles surprises. Vous êtes d'accord ?",
    "Question voyageurs : vous préparez tout à l'avance ou vous improvisiez sur place ?",
    "Un petit carnet de voyage change la façon de regarder un lieu. Vous notez quoi en voyage, vous ?",
    "Le meilleur moment pour photographier une ville : l'aube ou le crépuscule ? Répondez en commentaire !",
    "Anecdote : une rencontre en voyage qui vous a marqué, racontez-la en quelques lignes.",
    "Team valise légère ou team « au cas où » bien remplie ? Débat ouvert en commentaire !",
  ]),
  P("nova.music", 90, ["NovaMusic", "Musique", "Playlists"], [
    "une playlist pour travailler concentré", "un morceau découvert par hasard qui reste en tête",
    "une chanson qui donne la pêche dès le réveil", "un concert intimiste dans une petite salle",
    "un album écouté du début à la fin", "une mélodie jouée au piano dans un hall de gare",
    "un refrain repris en chœur entre amis", "une playlist spéciale trajet du matin",
    "un instrument appris petit à petit", "une chanson qui rappelle un souvenir précis",
    "un duo musical inattendu qui fonctionne très bien", "une soirée karaoké entre collègues",
    "un morceau doux pour finir la journée", "une découverte d'un artiste local",
    "une playlist pour cuisiner en dansant", "un concert en plein air un soir d'été",
    "une chanson entraînante pour faire du sport", "un vinyle retrouvé dans un carton",
    "une mélodie au violon qui émeut tout le monde", "un rythme qui fait taper du pied partout",
    "une playlist de détente pour le dimanche", "un chanteur de rue qui arrête les passants",
    "une chanson apprise en chœur à l'école", "un morceau qui traverse les générations",
    "une soirée jazz dans un petit club", "une playlist pour un long trajet en train",
    "un instrument nouveau essayé pour la première fois", "une chanson de film qui revient souvent",
    "un morceau énergique pour commencer la semaine", "une découverte musicale d'un autre pays",
  ], [
    "les musiques festives que vous écoutez à Noël", "une playlist douce pour le réveillon",
    "les chants de Noël traditionnels de votre région", "une ambiance musicale de marché de Noël",
    "les morceaux de fête qui reviennent chaque décembre", "une playlist cocooning près du sapin",
    "les musiques de Noël racontées depuis vos pays", "un concert de Noël suivi en famille",
  ], [
    "vos morceaux pour danser le soir du 31", "une playlist douce pour la première semaine de janvier",
    "les chansons qui ouvrent bien une nouvelle année", "votre premier morceau écouté en 2027, raconté en commentaire",
  ], [
    "Team playlist surprise ou team album en boucle ? Répondez en commentaire !",
    "Quelle chanson vous remet de bonne humeur à tous les coups ? Partagez-la en commentaire !",
    "Petite anecdote : un morceau découvert par hasard qui est devenu votre préféré, racontez-nous.",
    "Question musique : vous écoutez plutôt en journée pour vous concentrer ou le soir pour décompresser ?",
    "Un riff qui reste en tête toute la journée... vous en avez un en ce moment ?",
    "Astuce playlist : mélangez un vieux classique et une nouveauté, l'effet est souvent superbe. Vous testez ?",
    "Concert en grande salle ou petit club intimiste ? Répondez en commentaire, débat amical !",
    "La chanson de votre dernier voyage, elle vous rappelle quoi précisément ?",
  ]),
  P("nova.world", 90, ["NovaWorld", "Cultures", "Langues"], [
    "une salutation apprise dans une nouvelle langue", "une fête traditionnelle racontée par les habitants",
    "un plat typique découvert lors d'un échange", "une danse traditionnelle apprise en voyage",
    "une langue parlée dans la rue d'une autre ville", "une légende locale racontée le soir",
    "un artisanat transmis de génération en génération", "une musique traditionnelle écoutée en direct",
    "une coutume de politesse qui change selon les pays", "un marché coloré dans une autre culture",
    "une histoire familiale racontée en plusieurs langues", "un festival de rue plein de costumes",
    "une recette traditionnelle préparée ensemble", "un conte pour enfants d'un autre pays",
    "une façon différente de célébrer un anniversaire", "un alphabet nouveau découvert avec curiosité",
    "une danse de groupe lors d'une fête de village", "un instrument traditionnel entendu pour la vraie première fois",
    "une architecture qui raconte l'histoire d'une ville", "une langue des signes pour dire bonjour",
    "un proverbe local traduit avec soin", "une chorale qui chante dans sa langue maternelle",
    "un vêtement traditionnel porté avec fierté", "une tradition du thé partagée entre voisins",
    "un calendrier de fêtes différent du nôtre", "une histoire de migration racontée en famille",
    "un dialecte régional plein d'expressions savoureuses", "une cérémonie du thé ou du café partagée",
    "un jeu traditionnel d'enfants dans un autre pays", "une bibliothèque communautaire dans un quartier",
  ], [
    "une présentation festive de NovaWorld : bientôt disponible", "NovaWorld arrive bientôt : les cultures du monde se racontent en fête",
    "une tradition de Noël racontée depuis un autre pays", "les fêtes de fin d'année vues depuis NovaWorld, bientôt disponible",
    "un conte de Noël d'une autre culture, bientôt sur NovaWorld", "les marchés de Noël racontés du monde entier",
    "NovaWorld, bientôt disponible : des traditions de Noël partagées en douceur", "une célébration de Noël différente, présentée bientôt sur NovaWorld",
  ], [
    "NovaWorld, bientôt disponible : vos vœux du Nouvel An du monde entier", "une présentation de Nouvel An pour NovaWorld, bientôt disponible",
    "les traditions du Nouvel An racontées dans le monde, bientôt sur NovaWorld", "un premier message de 2027 venu d'une autre culture, bientôt sur NovaWorld",
  ], [
    "NovaWorld, bientôt disponible : un espace pour raconter les cultures du monde, ensemble.",
    "Question cultures : quelle salutation dans une autre langue avez-vous apprise récemment ? Racontez en commentaire.",
    "Team voyage pour découvrir une culture ou team échanges en ligne depuis chez soi ? Répondez en commentaire !",
    "Un proverbe d'un autre pays que vous aimez bien ? Partagez-le, on adore les découvrir.",
    "Petite anecdote : une coutume découverte en voyage qui vous a bluffé, racontez-la en commentaire.",
    "Apprendre quelques mots d'une langue change un voyage entier. Vous connaissez combien de « merci » différents ?",
    "Les fêtes ne se vivent pas pareil partout, et c'est magnifique. La plus belle tradition que vous ayez découverte ?",
    "Question douceur : une histoire de votre famille venue d'ailleurs ? Quelques lignes en commentaire nous feraient plaisir.",
  ]),
];

// ---- Modèles de phrases (preuves par slots du profil) ----
const T = [
  (a: string, b: string) => `Team ${a} ou Team ${b} ? Répondez en commentaire, débat ouvert !`,
  (a: string, b: string) => `Petit débat : ${a}, vraiment au-dessus du lot ? Dites-le en commentaire.`,
  (a: string, b: string) => `Question pour vous : quel est votre meilleur souvenir lié à ${a} ? Racontez en commentaire !`,
  (a: string) => `Mini-sondage : ${a}, c'est un plaisir du quotidien ou un vrai moment spécial ? Répondez en commentaire !`,
  (a: string) => `Devinette du jour : que recherche-t-on toujours quand on parle de ${a} ? Réponse demain, à vous de jouer !`,
  (a: string) => `Astuce simple : commencez doucement avec ${a}, la régularité change tout. Vous testez ce week-end ?`,
  (a: string) => `À tester cette semaine : quelques minutes consacrées à ${a}. Vous nous racontez en commentaire ?`,
  (a: string) => `On a pensé à vous : ${a}, c'est souvent plus simple qu'on ne le croit. Votre avis ?`,
  (a: string) => `Petite anecdote : tout peut commencer par ${a}, et changer une journée entière. Vous avez un exemple ?`,
  (a: string) => `Le saviez-vous ? On se pose souvent beaucoup de questions sur ${a}. La vôtre, c'est laquelle ?`,
  (a: string) => `Sondage éclair : plutôt ${a} en solo ou à plusieurs ? Répondez en commentaire !`,
  (a: string) => `Conseil du jour : parlez-en autour de vous, ${a} se découvre souvent mieux à plusieurs.`,
  (a: string) => `Question douce : qu'est-ce qui vous attire le plus dans ${a} ? On lit tout en commentaire.`,
  (a: string, b: string) => `Duel amical : ${a} contre ${b}, vous choisissez quoi ? Répondez en commentaire !`,
  (a: string) => `Envie de nouveauté ? Lancez-vous dans ${a}, même cinq minutes suffisent pour commencer.`,
  (a: string) => `Racontez-nous : votre premier contact avec ${a}, c'était quand et comment ?`,
  (a: string) => `Petit rituel : glissez ${a} dans votre journée, et observez ce que ça change.`,
  (a: string) => `Question ouverte : si vous deviez recommander ${a} à un ami, vous diriez quoi en une phrase ?`,
  (a: string, b: string) => `Et vous, plutôt ${a} ou plutôt ${b} ? Répondez en commentaire, on compte les votes !`,
  (a: string) => `Inspiration du jour : ${a} mérite qu'on y regarde de plus près. Votre premier pas, ce serait lequel ?`,
  (a: string) => `On vous écoute : qu'est-ce que ${a} vous évoque, en un mot ?`,
  (a: string) => `Défi tout doux : essayez ${a} cette semaine et venez nous dire ce que ça donne !`,
  (a: string) => `Curiosité : est-ce que ${a} vous a déjà surpris ? Racontez en commentaire.`,
  (a: string) => `Bonne habitude : revenez à ${a} régulièrement, même un tout petit peu. Vous le faites déjà ?`,
];
const RIDDLES = [
  "Devinette : qu'est-ce qui a des dents mais ne mord jamais ? Un peigne ! Vous aviez trouvé ?",
  "Devinette : plus il y en a, moins on en voit. Ce sont les ténèbres... des ténèbres, bien sûr. Vous aviez la réponse ?",
  "Devinette : qu'est-ce qui court mais n'a jamais de jambes ? Une rivière ! Simple, non ?",
  "Devinette : je vous suis partout mais je ne fais aucun bruit. Qui suis-je ? Mon ombre ! Réponse en commentaire si vous pensiez autre chose.",
  "Devinette : qu'est-ce qui a un cou mais pas de tête ? Une bouteille ! Vous aviez trouvé du premier coup ?",
  "Devinette : je grandis quand on me nourrit, je meurs quand on me donne à boire. Le feu ! Vous aviez deviné ?",
  "Devinette : qu'est-ce qui a des clés mais n'ouvre aucune porte classique ? Un piano ! Belle trouvaille, non ?",
  "Devinette : on me remplit en me creusant. Un puits, évidemment ! Votre réponse était la même ?",
  "Devinette : qu'est-ce qui a une tête et une queue, mais aucun corps ? Une pièce de monnaie ! Vous aviez trouvé ?",
  "Devinette : je parle toutes les langues sans jamais ouvrir la bouche. Qui suis-je ? Un écho ! Plutôt malin, non ?",
  "Devinette : qu'est-ce qui monte et descend sans jamais bouger de place ? Un escalier ! Vous pensiez à autre chose ?",
  "Devinette : je suis toujours devant toi, mais on ne me verra jamais vraiment. L'avenir ! Vous aviez la réponse ?",
];
const CX_T = [
  (a: string) => `Spécial Noël : on parle de ${a} ! Racontez-nous votre version en commentaire. #NovaChristmas #Noel2026`,
  (a: string) => `Ambiance Noël : et vous, qu'est-ce que vous pensez de ${a} ? Dites-le en commentaire ! #NovaChristmas #Noel2026`,
  (a: string) => `Idée des fêtes : misez sur ${a} pour un moment tout doux. Vous testez ? #NovaChristmas #Noel2026`,
  (a: string) => `Noël arrive : ${a}, on en parle avec le sourire en commentaire ! #NovaChristmas #Noel2026`,
  (a: string) => `Question de Noël : votre avis sur ${a} ? Répondez en commentaire, on lit tout ! #NovaChristmas #Noel2026`,
  (a: string) => `Douceur des fêtes : ${a} vous inspire quoi ? Partagez en commentaire. #NovaChristmas #Noel2026`,
  (a: string) => `Côté fêtes : ${a} fait partie de vos traditions ? Racontez en commentaire ! #NovaChristmas #Noel2026`,
  (a: string) => `Petit moment de Noël : parlons de ${a}, simplement et avec le sourire. #NovaChristmas #Noel2026`,
];
const NY_T = [
  (a: string) => `Bonne année ! On commence 2027 avec ${a}. Et vous, vous mettez quoi en premier en commentaire ? #NouvelAn2027 #NovaNewYear`,
  (a: string) => `Nouvel An : ${a}, belle idée pour démarrer 2027 en douceur. Vous embarquez ? #NouvelAn2027 #NovaNewYear`,
  (a: string) => `Premier message de l'année : parlons de ${a} ensemble, en commentaire ! #NouvelAn2027 #NovaNewYear`,
  (a: string) => `2027 commence : et si on parlait de ${a} ? À vous de jouer en commentaire. #NouvelAn2027 #NovaNewYear`,
];

// PRNG déterministe
function rng(seedNum: number) {
  let s = seedNum >>> 0 || 1;
  return () => { s = (s * 1664525 + 1013904223) >>> 0; return s / 4294967296; };
}
const shuffle = <T,>(arr: T[], r: () => number) => {
  const a = [...arr];
  for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(r() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; }
  return a;
};
const norm = (s: string) => s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^\w\s]/g, " ").replace(/\s+/g, " ").trim();

// Heure de Paris (UTC+1 en hiver) -> ISO Z
const isoZ = (y: number, m: number, d: number, hParis: number) =>
  new Date(Date.UTC(y, m - 1, d, hParis - 1)).toISOString();
const addDays = (y: number, m: number, d: number, n: number) => {
  const dt = new Date(Date.UTC(y, m - 1, d + n)); return [dt.getUTCFullYear(), dt.getUTCMonth() + 1, dt.getUTCDate()] as const;
};

type Post = { caption: string; hashtags: string[]; theme: "standard" | "christmas" | "newyear"; publish_at: string };
const usedNorm = new Set<string>();

function uniqueCaption(c: string, fallback: () => string): string {
  let cur = c, guard = 0;
  while ((usedNorm.has(norm(cur)) || cur.length > 280) && guard++ < 60) cur = fallback();
  usedNorm.add(norm(cur));
  return cur;
}

mkdirSync(join(import.meta.dir, "..", "texts"), { recursive: true });
let total = 0;

for (const [pi, prof] of PROFILES.entries()) {
  const r = rng(20261215 + pi * 7919);
  const stdCount = prof.count - 12; // 8 Noël + 4 Nouvel An
  const captions: string[] = [];
  // 1) seeds rédigées à la main (qualité éditoriale)
  for (const s of prof.seed) captions.push(s);
  // 2) devinettes (répartition globale, une par profil en tournée)
  const riddleIdx = pi % RIDDLES.length;
  captions.push(`[${prof.u.split(".")[1] ?? prof.u}] ${RIDDLES[riddleIdx].replace(/^Devinette/, "Devinette")}`);
  // adapter le préfixe pour rester naturel : on retire le crochet si présent
  captions[captions.length - 1] = captions[captions.length - 1].replace(/^\[[^\]]+\]\s*/, "");
  // 3) combinaisons modèles × sujets, dédupliquées
  const combos: Array<[number, string, string]> = [];
  for (let ti = 0; ti < T.length; ti++) for (const a of prof.topics) for (const b of prof.topics) if (a !== b) combos.push([ti, a, b]);
  let ci = 0;
  const shuffled = shuffle(combos, r);
  while (captions.length < stdCount) {
    const [ti, a, b] = shuffled[ci++];
    let c = T[ti](a, b);
    c = uniqueCaption(c, () => T[Math.floor(r() * T.length)](prof.topics[Math.floor(r() * prof.topics.length)], prof.topics[Math.floor(r() * prof.topics.length)]));
    if (!captions.includes(c)) captions.push(c);
  }
  const posts: Post[] = [];

  // --- Programmation ---
  // Noël : 18→25 déc. 2026, Nouvel An : 30 déc., 31 déc., 1er et 2 janv.
  const cxHours = [11, 18, 10, 19, 12, 17, 9, 20];
  const nyDates: Array<[number, number, number, number]> = [[2026, 12, 30, 18], [2026, 12, 31, 20], [2027, 1, 1, 12], [2027, 1, 2, 17]];

  // Standard futurs : créneaux avant/après les fêtes, puis répartis jusqu'au ~27 mars 2027 (max 2/jour)
  const futureSlots: Array<[number, number, number, number]> = [];
  const earlyHours = [9, 19, 10, 18, 12, 20, 11, 17];
  // 16 & 17 déc. : 2/jour (4), 27 déc. 1, 28 déc. 2, 29 déc. 1 (4) => 8 créneaux
  const earlyDays: Array<[number, number, number, number]> = [[2026, 12, 16, 2], [2026, 12, 17, 2], [2026, 12, 27, 1], [2026, 12, 28, 2], [2026, 12, 29, 1]];
  let eh = 0;
  for (const [y, m, d, n] of earlyDays) for (let k = 0; k < n; k++) futureSlots.push([y, m, d, earlyHours[eh++ % earlyHours.length]]);
  // À partir du 4 janv. : 2/jour certains jours, 1/jour sinon, jusqu'au 27 mars 2027 environ
  const remainingAfterEarly = stdCount - 5 - futureSlots.length;
  const startOffset = (() => { const s = new Date(Date.UTC(2027, 0, 4)); const e = new Date(Date.UTC(2027, 2, 27)); return Math.round((e.getTime() - s.getTime()) / 86400000); })();
  const hourCycle = [9, 12, 17, 20, 10, 19, 11, 18];
  let placed = 0, dayIdx = 0;
  const dayPlan = new Map<number, number>();
  // On répartit uniformément remainingAfterEarly publications sur startOffset jours (0, 1 ou 2 par jour)
  for (let i = 0; i < remainingAfterEarly; i++) {
    const di = Math.floor((i * (startOffset + 1)) / remainingAfterEarly);
    dayPlan.set(di, (dayPlan.get(di) ?? 0) + 1);
  }
  for (const di of [...dayPlan.keys()].sort((a, b) => a - b)) {
    const [y, m, d] = addDays(2027, 1, 4, di);
    const n = Math.min(2, dayPlan.get(di)!);
    for (let k = 0; k < n; k++) futureSlots.push([y, m, d, hourCycle[(dayIdx + k) % hourCycle.length]]);
    placed += n; dayIdx++;
  }
  void placed;

  // Assemblage standard : 5 immédiates (dernières 48 h) puis les créneaux futurs
  const immediateISO = [
    new Date(Date.UTC(2026, 11, 13, 12, 39)).toISOString(), // 13/12 13h39 Paris
    new Date(Date.UTC(2026, 11, 14, 8, 15)).toISOString(),
    new Date(Date.UTC(2026, 11, 14, 19, 45)).toISOString(),
    new Date(Date.UTC(2026, 11, 15, 7, 30)).toISOString(),
    new Date(Date.UTC(2026, 11, 15, 13, 39)).toISOString(),
  ];
  captions.slice(0, stdCount).forEach((caption, i) => {
    const publish_at = i < 5 ? immediateISO[i] : isoZ(...futureSlots[i - 5]);
    posts.push({ caption, hashtags: [...prof.tags], theme: "standard", publish_at });
  });
  // Noël
  prof.cx.forEach((a, i) => {
    const [y, m, d] = addDays(2026, 12, 18, i);
    const caption = uniqueCaption(CX_T[i % CX_T.length](a), () => CX_T[Math.floor(r() * CX_T.length)](a));
    posts.push({ caption, hashtags: [...prof.tags, "NovaChristmas", "Noel2026"], theme: "christmas", publish_at: isoZ(y, m, d, cxHours[i]) });
  });
  // Nouvel An
  prof.ny.forEach((a, i) => {
    const [y, m, d, h] = nyDates[i];
    const caption = uniqueCaption(NY_T[i % NY_T.length](a), () => NY_T[Math.floor(r() * NY_T.length)](a));
    posts.push({ caption, hashtags: [...prof.tags, "NouvelAn2027", "NovaNewYear"], theme: "newyear", publish_at: isoZ(y, m, d, h) });
  });
  posts.sort((x, y) => x.publish_at.localeCompare(y.publish_at));
  if (posts.length !== prof.count) throw new Error(`${prof.u}: ${posts.length} != ${prof.count}`);
  writeFileSync(join(import.meta.dir, "..", "texts", `${prof.u}.json`), JSON.stringify(posts, null, 1) + "\n");
  total += posts.length;
  console.log(`${prof.u}: ${posts.length} (standard ${posts.filter(p => p.theme === "standard").length}, noel ${posts.filter(p => p.theme === "christmas").length}, nouvelan ${posts.filter(p => p.theme === "newyear").length})`);
}
console.log(`TOTAL: ${total}`);
