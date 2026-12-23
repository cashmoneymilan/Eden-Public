import SwiftUI

/// A recognisable picture for a food, from its name: a drink looks like a drink, eggs like eggs.
/// the user asked for these (2026-10-09), so food is the one place Life uses emoji: they're the clearest
/// pictures of food iOS has (SF Symbols has no egg, banana or steak). Unknown foods get a plate.
nonisolated enum FoodIcon {
    /// Ordered: the first rule whose word appears in the name wins, so specific words come before broad ones
    /// ("chocolate milk" is milk, "egg whites" is egg, "protein bar" is a bar, "protein shake" is a shake).
    static let rules: [(words: [String], emoji: String)] = [
        (["egg", "eggs", "omelette", "omelet"], "🥚"),
        (["protein shake", "shake", "smoothie", "whey", "casein", "protein powder"], "🥤"),
        (["protein bar", "granola bar", "bar"], "🍫"),
        (["coffee", "espresso", "latte", "americano", "cappuccino"], "☕️"),
        (["tea", "matcha"], "🍵"),
        (["milk", "kefir"], "🥛"),
        (["beer"], "🍺"), (["wine"], "🍷"),
        (["water", "sparkling", "soda", "pop", "cola", "coke", "pepsi", "mountain dew", "sprite", "juice",
          "energy drink", "red bull", "celsius", "gatorade", "electrolyte", "drink", "lemonade"], "🥤"),
        (["yogurt", "yoghurt", "skyr", "cottage cheese"], "🥣"),
        (["oat", "oats", "oatmeal", "cereal", "granola", "porridge"], "🥣"),
        (["cheese"], "🧀"),
        (["chicken", "turkey"], "🍗"),
        (["beef", "steak", "burger", "patty", "ground meat"], "🥩"),
        (["pork", "bacon", "ham", "sausage"], "🥓"),
        (["salmon", "tuna", "fish", "cod", "tilapia", "shrimp", "prawn", "sushi"], "🐟"),
        (["rice"], "🍚"),
        (["pasta", "spaghetti", "noodle", "noodles", "ramen", "macaroni"], "🍝"),
        (["pizza"], "🍕"),
        (["sandwich", "sub", "wrap", "burrito", "taco"], "🌯"),
        (["bread", "toast", "bagel", "bun", "tortilla", "pita", "croissant"], "🍞"),
        (["potato", "potatoes", "fries"], "🥔"),
        (["salad", "lettuce", "spinach", "greens", "kale"], "🥗"),
        (["broccoli", "vegetable", "veggies", "carrot", "pepper", "cucumber", "tomato"], "🥦"),
        (["banana"], "🍌"), (["apple"], "🍎"), (["orange", "clementine", "mandarin"], "🍊"),
        (["berries", "blueberry", "blueberries", "strawberry", "strawberries", "raspberry"], "🫐"),
        (["grape", "grapes"], "🍇"), (["avocado"], "🥑"), (["pineapple"], "🍍"), (["mango"], "🥭"),
        (["peanut butter", "almond butter", "nut", "nuts", "almonds", "peanuts", "cashew", "walnut"], "🥜"),
        (["chocolate", "candy", "cookie", "cookies", "cake", "donut", "ice cream", "dessert"], "🍪"),
        (["chips", "crisps", "popcorn", "pretzel", "cracker", "crackers"], "🍿"),
        (["soup", "stew", "chili"], "🍲"),
        (["bean", "beans", "lentil", "lentils", "chickpea", "hummus", "tofu"], "🫘"),
    ]

    static func emoji(for name: String) -> String {
        let text = " " + name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }.reduce(into: "") { $0.append($1) } + " "
        for rule in rules where rule.words.contains(where: { text.contains(" \($0) ") }) { return rule.emoji }
        return "🍽️"
    }
}

/// The food picture in a soft round tile, sized to sit beside a line of text.
struct FoodIconView: View {
    var name: String
    var size: CGFloat = 32
    @Environment(\.look) var look
    var body: some View {
        Text(FoodIcon.emoji(for: name))
            .font(.system(size: size * 0.55))
            .frame(width: size, height: size)
            .background(Circle().fill(look.raise))
            .accessibilityHidden(true)
    }
}
