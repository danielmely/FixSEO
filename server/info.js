// Plain-English explanations shown when a user taps any check:
// `what` = what it is, `why` = why it matters for ranking / customers.
export const INFO = {
  title: {
    what: "The page title is the clickable headline Google shows for your page in search results. It also appears on the browser tab.",
    why: "It is one of the strongest signals Google uses to understand your page, and it is the first thing a searcher reads. A clear title of about 30–60 characters that says what you do and where you do it gets more clicks. Titles that are missing, too long (cut off) or too short waste that space.",
  },
  meta_description: {
    what: "The meta description is the short summary (about 70–160 characters) that can appear under your title in search results.",
    why: "Google does not use it to rank you directly, but a good one convinces people to click your result instead of a competitor's. A missing one means Google picks random text from the page, which is often unhelpful.",
  },
  h1: {
    what: "The H1 is the main headline at the top of the page's content. A page should have exactly one.",
    why: "It tells Google and visitors what the page is about in one line. Zero or multiple H1s confuse that message and make the page structure harder for search engines and screen readers to follow.",
  },
  subheadings: {
    what: "Subheadings (H2s) break the page into sections, like chapter titles.",
    why: "They make long pages easier to scan and show Google the topics the page covers. Pages with clear sections tend to keep visitors longer and can win extra spots in search results.",
  },
  image_alt: {
    what: "Alt text is a short written description attached to an image.",
    why: "Screen readers read it aloud for blind and low-vision visitors, and Google uses it to understand your images and show them in image search. Missing alt text hurts accessibility and loses free traffic.",
  },
  content_length: {
    what: "This measures how much real written content is on the page.",
    why: "Very thin pages give Google little to work with, so they rarely rank. Around 300+ useful words lets you cover what customers ask about and include the words they search for.",
  },
  internal_links: {
    what: "Internal links are links from one page of your site to another.",
    why: "They help Google discover all your pages and understand which ones matter most. They also guide visitors to your services and contact page, which leads to more calls and bookings.",
  },
  canonical: {
    what: "A canonical tag tells Google which web address is the 'official' version of a page.",
    why: "The same page can often be reached by several addresses (with or without www, with tracking codes, and so on). Without a canonical tag Google may treat them as duplicates and split your ranking power between them.",
  },
  https: {
    what: "HTTPS means the connection between your site and the visitor is encrypted (the padlock in the browser).",
    why: "Google uses it as a ranking signal, and browsers warn visitors that sites without it are 'Not secure'. That warning scares customers away, especially if they are filling in a contact form.",
  },
  speed: {
    what: "This measures how quickly your server starts sending the page after someone asks for it.",
    why: "Slow sites frustrate visitors, who leave, and Google favors fast sites, especially on phones. Most of your customers are likely searching from a phone, where patience is short.",
  },
  viewport: {
    what: "The viewport tag tells phones how to size your page to fit the screen.",
    why: "Without it, phones show a tiny zoomed-out desktop page that is hard to read. Google ranks sites mainly by their mobile version, so a page that isn't mobile-friendly is held back.",
  },
  robots: {
    what: "robots.txt is a small file at the root of your site that tells search engines which areas they may visit.",
    why: "It is a standard part of a healthy site and a convenient place to point Google to your sitemap. It must be written carefully, because a wrong line can hide your whole site from Google.",
  },
  sitemap: {
    what: "An XML sitemap is a list of your important pages that you hand to Google.",
    why: "It helps Google find and index new or updated pages faster, especially on newer sites with few links pointing to them.",
  },
  noindex: {
    what: "A 'noindex' instruction tells Google not to show a page in search results.",
    why: "It is sometimes left switched on by accident (for example while a site was being built). If it is on for a page you want customers to find, that page cannot appear in Google at all.",
  },
  structured_data: {
    what: "Structured data (schema) is hidden code that describes your page to search engines in a standard format, such as 'this is a business, here is its name and phone number'.",
    why: "It helps Google understand your business precisely and can unlock richer search results such as star ratings, hours and business details.",
  },
  mixed_content: {
    what: "Mixed content is when a secure (https) page loads some images or files over an insecure (http) connection.",
    why: "Browsers may block those files or show a security warning, which breaks parts of the page and makes visitors distrust the site.",
  },
  lang: {
    what: "The language setting tells browsers and search engines what language the page is written in.",
    why: "It helps Google show your page to the right audience, and helps browsers and screen readers pronounce and translate the page correctly.",
  },
  open_graph: {
    what: "Open Graph tags control how your page looks when someone shares the link on Facebook, text messages and other apps (title, description and picture).",
    why: "A good preview card gets far more clicks than a bare link. Shares and clicks from social media also bring in extra visitors.",
  },
  twitter_card: {
    what: "A Twitter/X card tag controls how your link previews on X (Twitter).",
    why: "It gives shared links a proper preview image and title instead of a plain link, which earns more clicks.",
  },
  social_links: {
    what: "This checks whether your site links to your social media profiles such as Facebook, Instagram or YouTube.",
    why: "Linking them connects your website with your online presence, builds trust with customers, and helps Google recognize all of them as the same business.",
  },
  same_as: {
    what: "'sameAs' is a line in your structured data that lists your official social and business profiles.",
    why: "It tells Google that those profiles belong to the same business as your website, which strengthens how Google understands who you are.",
  },
  outbound: {
    what: "Outbound links are links from your page to other trustworthy websites.",
    why: "Linking to credible sources (such as manufacturers, code references or associations) shows you are a real, well-connected business and makes your content more useful.",
  },
  backlinks: {
    what: "Backlinks are links from other websites to yours.",
    why: "They are one of the strongest ranking signals, because each one is like a vote of confidence. We can't measure them yet, so this item is shown for information only and isn't part of your score.",
  },
  local_schema: {
    what: "LocalBusiness schema is hidden code that tells Google your business name, address, phone number, hours and the area you serve.",
    why: "It is a key signal for 'near me' and map results. It helps Google be certain who and where you are, which matters for ranking in your service area.",
  },
  phone: {
    what: "This checks that your phone number is written as visible text on the page.",
    why: "Customers who find you want to call right away, and Google compares the number on your site with your Google Business Profile. If either is missing or different, you lose calls and trust signals.",
  },
  tel_link: {
    what: "A tap-to-call link turns your phone number into a button that dials when tapped on a phone.",
    why: "Most local searches happen on phones. Making it one tap to call removes friction and turns more visitors into customers.",
  },
  address: {
    what: "This checks that your business street address appears on your site.",
    why: "Google matches the address on your website with your Google Business Profile and other listings. A consistent, visible address is a core local ranking signal and tells customers where you operate.",
  },
  maps: {
    what: "This checks for a Google Map or a link to your Google Business Profile on the site.",
    why: "It reinforces your location for Google, and gives customers directions and an easy path to leave reviews.",
  },
  hours: {
    what: "This checks that your business opening hours are listed on the site.",
    why: "Customers want to know when you are open, and Google can show your hours in search results. Missing hours can send people to a competitor whose hours are clear.",
  },
  reviews: {
    what: "This checks for customer reviews or testimonials on the page.",
    why: "Reviews build trust and are one of the biggest factors in whether someone picks you. Real reviews also give Google fresh, relevant content about your service.",
  },
  service_area: {
    what: "This checks whether the page mentions the towns or areas you serve.",
    why: "People search with a place name, like 'plumber in Tampa'. If your site never names the places you work, Google has little reason to show you for those searches.",
  },
};
