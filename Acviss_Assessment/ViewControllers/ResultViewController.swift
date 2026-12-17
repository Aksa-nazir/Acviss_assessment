//
//  ResultViewController.swift
//  Acviss_assessment
//
//  Created by aksa nazir on 17/12/26.
//

import UIKit

final class ResultViewController: UIViewController {
    private let result: ScanResult
    private let retry: () -> Void

    init(result: ScanResult, retry: @escaping () -> Void) {
        self.result = result
        self.retry = retry
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        for (title, image) in [("Original crop", result.original), ("Grayscale", result.grayscale),
                               ("Contrast enhanced", result.enhanced),
                               ("Full guide crop", result.guideCrop)] {
            let label = UILabel()
            label.text = title
            label.font = .preferredFont(forTextStyle: .headline)
            let imageView = UIImageView(image: image)
            imageView.contentMode = .scaleAspectFit
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: image.size.height / image.size.width).isActive = true
            stack.addArrangedSubview(label)
            stack.addArrangedSubview(imageView)
        }
        let button = UIButton(configuration: .filled(), primaryAction: UIAction(title: "Retry scan") {
            [unowned self] _ in retry()
        })
        stack.addArrangedSubview(button)

        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.addSubview(stack)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }
}
